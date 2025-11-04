#!/bin/bash

set -euo pipefail

# Function to display usage
usage() {
    cat <<EOF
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
EOF
}

# Get current namespace from kubectl context
get_current_namespace() {
    local ns
    ns=$(kubectl config view --minify --output 'jsonpath={..namespace}' 2>/dev/null || echo "")
    if [[ -z "$ns" ]]; then
        ns="default"
    fi
    echo "$ns"
}

# Initialize variables
RESOURCE_TYPE=""
RESOURCE_NAME=""
NAMESPACE=""
HELM_RELEASE=""
HELM_NAMESPACE=""
FORCE=false

# Parse command-line arguments
while [[ $# -gt 0 ]]; do
    case $1 in
    -n | --namespace)
        if [[ -z "${2:-}" ]]; then
            echo "Error: $1 requires a value"
            usage
            exit 1
        fi
        NAMESPACE="$2"
        shift 2
        ;;
    --helm-namespace)
        if [[ -z "${2:-}" ]]; then
            echo "Error: --helm-namespace requires a value"
            usage
            exit 1
        fi
        HELM_NAMESPACE="$2"
        shift 2
        ;;
    --force)
        FORCE=true
        shift
        ;;
    --help | -h)
        usage
        exit 0
        ;;
    *)
        if [[ -z "$RESOURCE_TYPE" ]]; then
            RESOURCE_TYPE="$1"
        elif [[ -z "$RESOURCE_NAME" ]]; then
            RESOURCE_NAME="$1"
        elif [[ -z "$HELM_RELEASE" ]]; then
            HELM_RELEASE="$1"
        else
            echo "Error: Unexpected argument: $1"
            usage
            exit 1
        fi
        shift
        ;;
    esac
done

# Validate required arguments
if [[ -z "$RESOURCE_TYPE" || -z "$RESOURCE_NAME" || -z "$HELM_RELEASE" ]]; then
    echo "Error: Missing required arguments"
    usage
    exit 1
fi

# Set default namespaces if not provided
if [[ -z "$NAMESPACE" ]]; then
    NAMESPACE=$(get_current_namespace)
fi

if [[ -z "$HELM_NAMESPACE" ]]; then
    HELM_NAMESPACE="$NAMESPACE"
fi

# Verify kubectl is available
if ! command -v kubectl &>/dev/null; then
    echo "Error: kubectl is not installed or not in PATH"
    exit 1
fi

# Verify the resource exists
if ! kubectl get "$RESOURCE_TYPE" "$RESOURCE_NAME" -n "$NAMESPACE" &>/dev/null; then
    echo "Error: Resource $RESOURCE_TYPE/$RESOURCE_NAME not found in namespace $NAMESPACE"
    exit 1
fi

# Check if annotations or labels already exist
EXISTING_RELEASE_NAME=$(kubectl get "$RESOURCE_TYPE" "$RESOURCE_NAME" -n "$NAMESPACE" -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-name}' 2>/dev/null || echo "")
EXISTING_RELEASE_NAMESPACE=$(kubectl get "$RESOURCE_TYPE" "$RESOURCE_NAME" -n "$NAMESPACE" -o jsonpath='{.metadata.annotations.meta\.helm\.sh/release-namespace}' 2>/dev/null || echo "")
EXISTING_MANAGED_BY=$(kubectl get "$RESOURCE_TYPE" "$RESOURCE_NAME" -n "$NAMESPACE" -o jsonpath='{.metadata.labels.app\.kubernetes\.io/managed-by}' 2>/dev/null || echo "")

# Check if any Helm annotations or labels exist
HAS_EXISTING_HELM_METADATA=false
if [[ -n "$EXISTING_RELEASE_NAME" ]] || [[ -n "$EXISTING_RELEASE_NAMESPACE" ]] || [[ -n "$EXISTING_MANAGED_BY" ]]; then
    HAS_EXISTING_HELM_METADATA=true
fi

# Only proceed if no existing metadata OR force is requested
if [[ "$HAS_EXISTING_HELM_METADATA" == "true" ]]; then
    if [[ "$FORCE" == "false" ]]; then
        echo "Error: Resource $RESOURCE_TYPE/$RESOURCE_NAME already has Helm annotations or labels. Use --force to update them."
        if [[ -n "$EXISTING_RELEASE_NAME" ]] || [[ -n "$EXISTING_RELEASE_NAMESPACE" ]]; then
            echo "  Existing release: $EXISTING_RELEASE_NAME in namespace $EXISTING_RELEASE_NAMESPACE"
        fi
        if [[ -n "$EXISTING_MANAGED_BY" ]]; then
            echo "  Existing managed-by label: $EXISTING_MANAGED_BY"
        fi
        exit 1
    else
        echo "Overwriting existing Helm annotations and labels on $RESOURCE_TYPE/$RESOURCE_NAME..."
    fi
else
    echo "Adding Helm annotations and labels to $RESOURCE_TYPE/$RESOURCE_NAME..."
fi

# Add Helm annotations
kubectl annotate "$RESOURCE_TYPE" "$RESOURCE_NAME" \
    -n "$NAMESPACE" \
    meta.helm.sh/release-name="$HELM_RELEASE" \
    meta.helm.sh/release-namespace="$HELM_NAMESPACE" \
    --overwrite

# Add Helm labels
kubectl label "$RESOURCE_TYPE" "$RESOURCE_NAME" \
    -n "$NAMESPACE" \
    app.kubernetes.io/managed-by=Helm \
    --overwrite

echo "✓ Successfully adopted $RESOURCE_TYPE/$RESOURCE_NAME in namespace $NAMESPACE into Helm release $HELM_RELEASE in namespace $HELM_NAMESPACE"
