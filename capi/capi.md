
# ClusterAPI

## Refs
 - Ref 1: https://cluster-api.sigs.k8s.io/user/quick-start-operator
 - Ref 2: https://cluster-api-gcp.sigs.k8s.io/quick-start
 - Ref 3: https://cluster-api-gcp.sigs.k8s.io/prerequisites
 - Ref 4: https://kubernetes.io/blog/2024/04/05/diy-create-your-own-cloud-with-kubernetes-part-3/

## Steps
### Generate a JSON Key for service account and store it 
   - Create Service Account.
   ```
   gcloud iam service-accounts create clusterctl-account \
     --description="clusterctl service account" \
     --display-name="clusterctl Service Account"
   Created service account [clusterctl-account].
   Service account email: clusterctl-account@tubify-438815.iam.gserviceaccount.com
   ```
   - Save credentials to a file
   ```
   gcloud iam service-accounts keys create ./credentials.json \
     --iam-account=clusterctl-account@tubify-438815.iam.gserviceaccount.com
   ```
   - Create the required environment variable
   ```
   export GCP_B64ENCODED_CREDENTIALS=$( cat /path/to/gcp-credentials.json | base64 | tr -d '\n')
   ```
   - This service account needs to be given Editor (legacy) permissions. Else image creation fails. ![Alt text](../images/gcp-service-account-permissions.png "Permissions")
   
### Add CAPI operator, and cert manager repository [1]
   - Add CAPI operator, and cert manager repository
     ```
     helm repo add capi-operator https://kubernetes-sigs.github.io/cluster-api-operator
     helm repo add jetstack https://charts.jetstack.io --force-update
     helm repo update
     ```
   - Install cert manager
     ```
     helm install cert-manager jetstack/cert-manager --namespace cert-manager --create-namespace --set installCRDs=true
     ```
   - Deploy cluster API components with gcp provider
     ```
     helm install capi-operator capi-operator/cluster-api-operator --create-namespace -n capi-operator-system --set infrastructure.gcp.enabled=true --set configSecret.name=${CREDENTIALS_SECRET_NAME} --set configSecret.namespace=${CREDENTIALS_SECRET_NAMESPACE}  --wait --timeout 90s
     ```

   - [2] Setup the infrastructure provider
     ```
     kubectl apply -f capg.yaml
     ```


### Prerequisites [2]
   - Environment variables. Set the network name to default
   ```
   export GCP_REGION="<GCP_REGION>"
   export GCP_PROJECT="<GCP_PROJECT>"
   # Make sure to use same kubernetes version here as building the GCE image
   export KUBERNETES_VERSION=v1.37.1
   export GCP_CONTROL_PLANE_MACHINE_TYPE=n1-standard-2
   export GCP_NODE_MACHINE_TYPE=n1-standard-2
   export GCP_NETWORK_NAME=default
   export CLUSTER_NAME="cluster-0"
   ```
   - No need to create network since we are using the default VPC. Create a cloud router.
   ```
   gcloud compute routers create "${CLUSTER_NAME}-myrouter" --project="${GCP_PROJECT}" --region="${GCP_REGION}" --network="default"
   ```
   ```
   gcloud compute routers nats create "${CLUSTER_NAME}-mynat" --project="${GCP_PROJECT}" --router-region="${GCP_REGION}" --router="${CLUSTER_NAME}-myrouter" --nat-all-subnet-ip-ranges --auto-allocate-nat-external-ips
   ```
   - Building images. When running make to build the image, we need to setup a venv for python.
   ```
   # Export the GCP project id you want to build images in.
   export GCP_PROJECT_ID=<project-id>     # same as GCP_PROJECT

   # Export the path to the service account credentials created in the step above.
   export GOOGLE_APPLICATION_CREDENTIALS=</path/to/serviceaccount-key.json>

   # Clone the image builder repository if you haven't already.
   git clone https://github.com/kubernetes-sigs/image-builder.git image-builder

   # Change directory to images/capi within the image builder repository
   cd image-builder/images/capi

   # Run the Make target to generate GCE images.
   make build-gce-ubuntu-2604

   # Check that you can see the published images.
   gcloud compute images list --project ${GCP_PROJECT_ID} --no-standard-images --filter="family:capi-ubuntu-2604-k8s"

   # Export the IMAGE_ID from the above
   export IMAGE_ID="projects/${GCP_PROJECT_ID}/global/images/<image-name>"
   ```
### Provisioning a cluster [2]
   - Configure cluster parameters
   ```
   export CONTROL_PLANE_MACHINE_COUNT=1
   export WORKER_MACHINE_COUNT=1
   export IMAGE_ID=projects/tubify-438815/global/images/cluster-api-ubuntu-2604-v1-36-1-1797406870
   export CCM_VERSION="v37.1.0"                 // I have modified this
   export POD_CIDR="192.168.0.0/16"
   ```
   - Initialize GCP provider
   ```
   // Install the clusterctl binary
   $ clusterctl init -i gcp:v1.13.0
   Fetching providers
   Skipping installing cert-manager as it is already installed
   Installing provider="cluster-api" version="v1.15.0" targetNamespace="capi-system"
   Installing provider="bootstrap-kubeadm" version="v1.15.0" targetNamespace="capi-kubeadm-bootstrap-system"
   Installing provider="control-plane-kubeadm" version="v1.15.0" targetNamespace="capi-kubeadm-control-plane-system"
   Installing provider="infrastructure-gcp" version="v1.13.0" targetNamespace="capg-system"

   Your management cluster has been initialized successfully!

   You can now create your first workload cluster by running the following:

     clusterctl generate cluster [name] --kubernetes-version [version] | kubectl apply -f -

   ```
   - Generate cluster definition. Edit the below generated yaml to 
     - set the cloud-provider to external (from gce)
     - Remove the feature-gates, as this results in a crash in the processes.
   ```
   $ clusterctl generate cluster capi-gcp-quickstart -i gcp > capi-gcp-quickstart.yaml
   ```
   - Create the workload cluster.
   ```
   $ kubectl apply -f capi-gcp-quickstart.yaml
     Warning: cluster.x-k8s.io/v1beta1 Cluster is deprecated; use cluster.x-k8s.io/v1beta2 Cluster
     cluster.cluster.x-k8s.io/capi-gcp-quickstart configured
     gcpcluster.infrastructure.cluster.x-k8s.io/capi-gcp-quickstart created
     Warning: controlplane.cluster.x-k8s.io/v1beta1 KubeadmControlPlane is deprecated; use controlplane.cluster.x-k8s.io/v1beta2 KubeadmControlPlane
     kubeadmcontrolplane.controlplane.cluster.x-k8s.io/capi-gcp-quickstart-control-plane created
     gcpmachinetemplate.infrastructure.cluster.x-k8s.io/capi-gcp-quickstart-control-plane created
     Warning: cluster.x-k8s.io/v1beta1 MachineDeployment is deprecated; use cluster.x-k8s.io/v1beta2 MachineDeployment
     machinedeployment.cluster.x-k8s.io/capi-gcp-quickstart-md-0 created
     gcpmachinetemplate.infrastructure.cluster.x-k8s.io/capi-gcp-quickstart-md-0 created
     Warning: bootstrap.cluster.x-k8s.io/v1beta1 KubeadmConfigTemplate is deprecated; use bootstrap.cluster.x-k8s.io/v1beta2 KubeadmConfigTemplate
     kubeadmconfigtemplate.bootstrap.cluster.x-k8s.io/capi-gcp-quickstart-md-0 unchanged

   ```
   -  - The above command will generate a bunch of secrets

    $ kubectl get secrets
    NAME                                      TYPE                      DATA   AGE
    capi-gcp-quickstart-ca                    cluster.x-k8s.io/secret   2      95s
    capi-gcp-quickstart-control-plane-n6ghd   cluster.x-k8s.io/secret   2      91s
    capi-gcp-quickstart-etcd                  cluster.x-k8s.io/secret   2      95s
    capi-gcp-quickstart-kubeconfig            cluster.x-k8s.io/secret   1      95s
    capi-gcp-quickstart-proxy                 cluster.x-k8s.io/secret   2      95s
    capi-gcp-quickstart-sa                    cluster.x-k8s.io/secret   2      95s
    gcp-credentials                           Opaque                    1      114m


  - Use the kubeconfig secret above to generate the kubeconfig file
  ```
    $ kubectl --namespace=default get secret capi-gcp-quickstart-kubeconfig    -o jsonpath={.data.value} | base64 --decode    > cluster-0.kubeconfig
  ```

  - Use the above kubeconfig file to access the workload cluster
  ```
    $ kubectl --kubeconfig=cluster-0.kubeconfig get nodes
    NAME                                      STATUS     ROLES    AGE   VERSION
    capi-gcp-quickstart-control-plane-tgglj   NotReady   <none>   13m   v1.36.1
  ```

  - Install the container network
  ``` 
    $ kubectl --kubeconfig=cluster-0.kubeconfig apply -f ~/repos/kuberack/platforms/k8s/calico.yaml
  ``` 

  - Now the nodes are ready, and the calico pods are created. But coreDNS pods are not scheduled due to taints.
  ``` 
    $ kubectl --kubeconfig=cluster-0.kubeconfig get nodes
    NAME                                      STATUS   ROLES           AGE   VERSION
    capi-gcp-quickstart-control-plane-6zhnk   Ready    control-plane   15m   v1.36.1
    capi-gcp-quickstart-md-0-6dnmc-626bg      Ready    <none>          13m   v1.36.1
  ``` 

  - Remove taints
  ```
  $ kubectl --kubeconfig=cluster-0.kubeconfig taint nodes capi-gcp-quickstart-control-plane-6zhnk  node.cloudprovider.kubernetes.io/uninitialized:NoSchedule-
  $ kubectl --kubeconfig=cluster-0.kubeconfig taint nodes capi-gcp-quickstart-md-0-6dnmc-626bg node.cloudprovider.kubernetes.io/uninitialized:NoSchedule-
  ```

  - Additional taint on the worker node
  ```
  $ kubectl --kubeconfig=cluster-0.kubeconfig taint nodes capi-gcp-quickstart-md-0-6dnmc-626bg node.cluster.x-k8s.io/uninitialized:NoSchedule-
node/capi-gcp-quickstart-md-0-6dnmc-626bg untainted
  ```

  - Now the busybox pod is scheduled on the workload cluster, and we can lookup dns on the busybox pod.
  ```
  $ kubectl --kubeconfig=cluster-0.kubeconfig get pods
  NAME       READY   STATUS    RESTARTS   AGE
  busybox1   1/1     Running   0          3m45s

  $ kubectl --kubeconfig=cluster-0.kubeconfig exec busybox1 -- nslookup www.google.com
  Server:    10.96.0.10
  Address 1: 10.96.0.10 kube-dns.kube-system.svc.cluster.local

  Name:      www.google.com
  Address 1: 2001:4860:4829:7700::
  ```

