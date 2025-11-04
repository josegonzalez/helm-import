#Requires -Version 5.1

$ErrorActionPreference = "Stop"

function Show-Usage {
    @"
Usage: helm import <resource-type> <resource-name> <helm-release> [-n|--namespace <namespace>] [--helm-namespace <helm-namespace>] [--force]

Adopt a Kubernetes resource into a Helm release by adding Helm labels and annotations.

Arguments:
  resource-type          The Kubernetes resource type (e.g., deployment, service, configmap)
  resource-name          The name of the Kubernetes resource
  helm-release           The name of the Helm release to adopt the resource into (required)
  -n, --namespace        The namespace of the Kubernetes resource (defaults to current namespace)
  --helm-namespace       The namespace of the Helm release (defaults to the resource namespace)
  --force                Overwrite existing Helm annotations and labels if they already exist

Examples:
  helm import deployment my-app my-release
  helm import service my-svc my-release -n production --helm-namespace production
  helm import service my-svc my-release --namespace production --helm-namespace production --force
"@
    exit 1
}

function Get-CurrentNamespace {
    try {
        $ns = kubectl config view --minify --output 'jsonpath={..namespace}' 2>$null
        if ([string]::IsNullOrWhiteSpace($ns)) {
            return "default"
        }
        return $ns
    }
    catch {
        return "default"
    }
}

# Initialize variables
$script:RESOURCE_TYPE = ""
$script:RESOURCE_NAME = ""
$script:NAMESPACE = ""
$script:HELM_RELEASE = ""
$script:HELM_NAMESPACE = ""
$script:FORCE = $false

# Parse command-line arguments
$args = $args | Where-Object { $_ -ne $null }
$i = 0
while ($i -lt $args.Count) {
    $arg = $args[$i]
    switch ($arg) {
        { $_ -in "-n", "--namespace" } {
            if ($i + 1 -ge $args.Count -or [string]::IsNullOrWhiteSpace($args[$i + 1])) {
                Write-Host "Error: $arg requires a value"
                Show-Usage
            }
            $script:NAMESPACE = $args[$i + 1]
            $i += 2
            continue
        }
        "--helm-namespace" {
            if ($i + 1 -ge $args.Count -or [string]::IsNullOrWhiteSpace($args[$i + 1])) {
                Write-Host "Error: --helm-namespace requires a value"
                Show-Usage
            }
            $script:HELM_NAMESPACE = $args[$i + 1]
            $i += 2
            continue
        }
        "--force" {
            $script:FORCE = $true
            $i++
            continue
        }
        { $_ -in "--help", "-h" } {
            Show-Usage
        }
        default {
            if ([string]::IsNullOrWhiteSpace($script:RESOURCE_TYPE)) {
                $script:RESOURCE_TYPE = $arg
            }
            elseif ([string]::IsNullOrWhiteSpace($script:RESOURCE_NAME)) {
                $script:RESOURCE_NAME = $arg
            }
            elseif ([string]::IsNullOrWhiteSpace($script:HELM_RELEASE)) {
                $script:HELM_RELEASE = $arg
            }
            else {
                Write-Host "Error: Unexpected argument: $arg"
                Show-Usage
            }
            $i++
        }
    }
}

# Validate required arguments
if ([string]::IsNullOrWhiteSpace($script:RESOURCE_TYPE) -or 
    [string]::IsNullOrWhiteSpace($script:RESOURCE_NAME) -or 
    [string]::IsNullOrWhiteSpace($script:HELM_RELEASE)) {
    Write-Host "Error: Missing required arguments"
    Show-Usage
}

# Set default namespaces if not provided
if ([string]::IsNullOrWhiteSpace($script:NAMESPACE)) {
    $script:NAMESPACE = Get-CurrentNamespace
}

if ([string]::IsNullOrWhiteSpace($script:HELM_NAMESPACE)) {
    $script:HELM_NAMESPACE = $script:NAMESPACE
}

# Verify kubectl is available
if (-not (Get-Command kubectl -ErrorAction SilentlyContinue)) {
    Write-Host "Error: kubectl is not installed or not in PATH"
    exit 1
}

# Verify the resource exists
$resourceCheck = kubectl get $script:RESOURCE_TYPE $script:RESOURCE_NAME -n $script:NAMESPACE 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Host "Error: Resource $script:RESOURCE_TYPE/$script:RESOURCE_NAME not found in namespace $script:NAMESPACE"
    exit 1
}

# Check if annotations or labels already exist
$existingReleaseName = ""
$existingReleaseNamespace = ""
$existingManagedBy = ""

try {
    $existingReleaseName = kubectl get $script:RESOURCE_TYPE $script:RESOURCE_NAME -n $script:NAMESPACE -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-name}' 2>$null
    if ($null -eq $existingReleaseName) { $existingReleaseName = "" }
}
catch {
    $existingReleaseName = ""
}

try {
    $existingReleaseNamespace = kubectl get $script:RESOURCE_TYPE $script:RESOURCE_NAME -n $script:NAMESPACE -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-namespace}' 2>$null
    if ($null -eq $existingReleaseNamespace) { $existingReleaseNamespace = "" }
}
catch {
    $existingReleaseNamespace = ""
}

try {
    $existingManagedBy = kubectl get $script:RESOURCE_TYPE $script:RESOURCE_NAME -n $script:NAMESPACE -o jsonpath='{.metadata.labels.app\.kubernetes\.io/managed-by}' 2>$null
    if ($null -eq $existingManagedBy) { $existingManagedBy = "" }
}
catch {
    $existingManagedBy = ""
}

# Check if any Helm annotations or labels exist
$hasExistingHelmMetadata = $false
if (-not [string]::IsNullOrWhiteSpace($existingReleaseName) -or 
    -not [string]::IsNullOrWhiteSpace($existingReleaseNamespace) -or 
    -not [string]::IsNullOrWhiteSpace($existingManagedBy)) {
    $hasExistingHelmMetadata = $true
}

# Only proceed if no existing metadata OR force is requested
if ($hasExistingHelmMetadata) {
    if (-not $script:FORCE) {
        Write-Host "Error: Resource $script:RESOURCE_TYPE/$script:RESOURCE_NAME already has Helm annotations or labels. Use --force to update them."
        if (-not [string]::IsNullOrWhiteSpace($existingReleaseName) -or -not [string]::IsNullOrWhiteSpace($existingReleaseNamespace)) {
            Write-Host "  Existing release: $existingReleaseName in namespace $existingReleaseNamespace"
        }
        if (-not [string]::IsNullOrWhiteSpace($existingManagedBy)) {
            Write-Host "  Existing managed-by label: $existingManagedBy"
        }
        exit 1
    }
    else {
        Write-Host "Overwriting existing Helm annotations and labels on $script:RESOURCE_TYPE/$script:RESOURCE_NAME..."
    }
}
else {
    Write-Host "Adding Helm annotations and labels to $script:RESOURCE_TYPE/$script:RESOURCE_NAME..."
}

# Add Helm annotations
kubectl annotate $script:RESOURCE_TYPE $script:RESOURCE_NAME `
    -n $script:NAMESPACE `
    meta.helm.sh/release-name=$script:HELM_RELEASE `
    meta.helm.sh/release-namespace=$script:HELM_NAMESPACE `
    --overwrite

if ($LASTEXITCODE -ne 0) {
    Write-Host "Error: Failed to add Helm annotations"
    exit 1
}

# Add Helm labels
kubectl label $script:RESOURCE_TYPE $script:RESOURCE_NAME `
    -n $script:NAMESPACE `
    app.kubernetes.io/managed-by=Helm `
    --overwrite

if ($LASTEXITCODE -ne 0) {
    Write-Host "Error: Failed to add Helm labels"
    exit 1
}

Write-Host "Successfully adopted $script:RESOURCE_TYPE/$script:RESOURCE_NAME in namespace $script:NAMESPACE into Helm release $script:HELM_RELEASE in namespace $script:HELM_NAMESPACE"

