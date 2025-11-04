# helm-import

A Helm plugin to adopt existing Kubernetes resources into a Helm release by adding Helm labels and annotations.

## Install

Install the plugin directly from GitHub:

```bash
helm plugin install https://github.com/josegonzalez/helm-import
```

## Usage

```text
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
```

Note: After using this plugin to adopt a resource, you must install or upgrade the Helm chart to ensure the resource is properly imported into the chart manifest.
