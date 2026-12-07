
# Install OAuth2 proxy
 - Ref: https://kubernetes.github.io/ingress-nginx/examples/auth/oauth-external-auth/
 - Ref: https://headlamp.dev/docs/latest/installation/in-cluster/

# Cleanup
 - Ensure that the previously setup ingress, service, deployments are deleted.
   ```
     kubectl delete -f kuard-ingress.yaml
     kubectl delete -f kuard-svc.yaml
     kubectl delete -f kuard-deploy.yaml
   ```
# Steps to install Kubernetes Headlamp

 - First add the custom repo to the local helm repositories
   ```
     helm repo add headlamp https://kubernetes-sigs.github.io/headlamp/
   ```
 - Install headlamp
   ```
     helm install my-headlamp headlamp/headlamp --namespace kube-system
   ```
# Steps to install outh2-proxy

 - Install the cluster-issuer.
   ```
     kubectl apply -f cert-manager-cluster-issuer-prod.yaml
   ```
 - Create the oauth proxy. The oauth2-proxy.yaml is modified with the client id, client secret, and host.
   ```
     kubectl apply -f oauth2-proxy.yaml 
   ```

# Create a Service account token

 - Create a service account, get the token, and paste it in the Headlamp
   prompt.
   ```
     kubectl -n kube-system create serviceaccount headlamp-admin
     kubectl create clusterrolebinding headlamp-admin --serviceaccount=kube-system:headlamp-admin --clusterrole=cluster-admin
     kubectl create token headlamp-admin -n kube-system
   ```
