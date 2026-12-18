#!/bin/bash

###################
# Dependencies
###################
#
# ssh key ~/.ssh/shivkube_gcp is to be setup in the GCP project metadata
# gcloud is installed
# jq is installed
# yq is installed
#
# kubeadm*.yaml, calico yaml present in below location in cloud storage bucket
#   - gcloud auth login
#   - gcloud config set project tubify-438815
#   - create the cloud bucket platform-infrastructure
#   - gsutil cp kubeadm_*.yaml gs://platform-infrastructure/
#   - gsutil cp calico.yaml gs://platform-infrastructure/
#   - gsutil cp cloud_controller_manager.yaml gs://platform-infrastructure/
#   - Enable cloudresourcemanager.googleapis.com for the project
#   - Once all the nodes are up, we need to manually remove the taint 
#     from instance-1 node. This is because the taint is added by the
#     kubeadm_join.yaml (cloud provider is external) on the worker
#     node, and the cloud controller manager daemonset which is 
#     supposed to remove the taint runs only on the master
#     kubectl taint nodes instance-1 node.cloudprovider.kubernetes.io/uninitialized:NoSchedule-
#   - We need to manually add tags to the nodes. Else we get 
#     error "failed to ensure Load balancer"..
#     - gcloud compute instances add-tags k8s-master --tags=k8s-master
#     - gcloud compute instances add-tags instance-1 --tags=instance-1
#
# A firewall rule to enable IPIP traffic is added in project
#   - Firewall rule name : default-allow-ipip
#     Network            : default
#     Priority           : 1000
#     Direction          : Ingress
#     Action on match    : Allow
#     Target tags        : ipip-peer
#     Source filters
#     IP ranges          : 0.0.0.0/0
#     Protocols and ports: ipip



###################
# Utility Functions
###################

# Check if the vm is created successfully
# $1 = vm name
# $2 = zone
check_vm_creation () {
    # check if the VM is created, and running
    declare result=$(gcloud compute instances describe $1 --zone=$2 --format="json(name, status)" 2>&1)
    
    # Check if command executed successfully
    if [ $? -eq 0 ]
    then
      echo "Successfully executed gcloud command"
      echo $result
    else
      echo "Error in executing gcloud command"
      return 1
    fi
    
    # Check for Error
    if [[ $result = *ERROR:*  ]]; then
      echo "Error in listing VM"
      return 1
    fi
    
    # Get the name, status
    declare n=$(echo $result | jq .name | tr -d '"')
    declare s=$(echo $result | jq .status | tr -d '"')
    
    if [ $n != $1 ]
    then
      echo "Could not find VM"
      echo $n $1
      return 1
    fi
    
    echo $n
    
    if [ $s != RUNNING ]
    then
      echo "VM is not running"
      echo $s
      return 1
    fi
    
    echo "VM is running"
    return 0
}

# retry function
# $1 command to be executed
# $2 parameter to the command
retry_command () {
    # Set the maximum number of attempts
    max_attempts=5
    
    # Set a counter for the number of attempts
    attempt_num=1
    
    # Set a flag to indicate whether the command was successful
    success=false
    
    # Loop until the command is successful or the maximum number of attempts is reached
    while [ $success = false ] && [ $attempt_num -le $max_attempts ]; do
      # Execute the command
      $1 $2
    
      # Check the exit code of the command
      if [ $? -eq 0 ]; then
        # The command was successful
        success=true
      else
        # The command was not successful
        echo "Attempt $attempt_num failed. Trying again..."
        # Increment the attempt counter
        attempt_num=$(( attempt_num + 1 ))
	# delay
	sleep 10
      fi
    done
    
    # Check if the command was successful
    if [ $success = true ]; then
      # The command was successful
      echo "The command was successful after $attempt_num attempts."
      return 0
    else
      # The command was not successful
      echo "The command failed after $max_attempts attempts."
      return 1
    fi
}


# get the instance ip 
# $1 = vm name
# $2 = zone
get_instance_ip () {
    result=$(gcloud compute instances describe $1 --zone=$2 --format="json(networkInterfaces[0].accessConfigs[0].natIP)")
    ip=$(echo $result | jq .networkInterfaces[0].accessConfigs[0].natIP | tr -d '"')
    echo $ip
}


# copy file to remote, and execute script
# $1 = vm name
# $2 = ssh file name
bringup_k8s () {
    ip=$(get_instance_ip $1)
    scp -o "UserKnownHostsFile=/dev/null" k8s_pkg_install.sh shivkb@$ip:
    ssh -o "UserKnownHostsFile=/dev/null" -i ~/.ssh/$2 shivkb@$ip ./k8s_pkg_install.sh
}

# create the VMs
# $1 = name
# $2 = project
# $3 = vm type
# $4 = service account name
# $5 = image name
# $6 = zone
# $7 = gpu count
# $8 = gpu type
create_vm () {
# gcloud compute instances create $1 --project=$2 --zone=$6 --machine-type=$3 --network-interface=network-tier=PREMIUM,stack-type=IPV4_ONLY,subnet=default --can-ip-forward --no-restart-on-failure --maintenance-policy=TERMINATE --provisioning-model=SPOT --instance-termination-action=STOP --service-account=$4@developer.gserviceaccount.com --scopes=https://www.googleapis.com/auth/cloud-platform --tags=ipip-peer --create-disk=auto-delete=yes,boot=yes,device-name=$1,image=$5,mode=rw,size=100,type=projects/$2/zones/us-central1-a/diskTypes/pd-standard --no-shielded-secure-boot --shielded-vtpm --shielded-integrity-monitoring --labels=goog-ec-src=vm_add-gcloud --reservation-affinity=any --accelerator=count=$7,type=$8
gcloud compute instances create $1 --project=$2 --zone=$6 --machine-type=$3 --network-interface=network-tier=PREMIUM,stack-type=IPV4_ONLY,subnet=default --can-ip-forward --no-restart-on-failure --maintenance-policy=TERMINATE --provisioning-model=SPOT --instance-termination-action=STOP --service-account=$4@developer.gserviceaccount.com --scopes=https://www.googleapis.com/auth/cloud-platform --tags=ipip-peer --create-disk=auto-delete=yes,boot=yes,device-name=$1,image=$5,mode=rw,size=100,type=projects/$2/zones/us-central1-a/diskTypes/pd-standard --no-shielded-secure-boot --shielded-vtpm --shielded-integrity-monitoring --labels=goog-ec-src=vm_add-gcloud --reservation-affinity=any
}


###################
# Main Script
###################


# create the vms
ssh_file=gcp_shivkb
pr=tubify-438815
sa=753257145360-compute 
# im=projects/ubuntu-os-cloud/global/images/ubuntu-minimal-2204-jammy-v20250530
# im=talos
im=https://www.googleapis.com/compute/v1/projects/fedora-coreos-cloud/global/images/fedora-coreos-46-20260924-91-1-gcp-x86-64
zo=us-central1-a
# gpu_type=nvidia-tesla-t4
echo "Creating VMs"
# create_vm pytorch-1 tubify-438815 n1-standard-2 $sa $im $zo 1 $gpu_type
create_vm pytorch-1 tubify-438815 n1-standard-2 $sa $im $zo

# check if the VMs are created
echo "Checking if VMs are created"
retry_command check_vm_creation pytorch-1 $zo

# Setup the kubeconfig file
ip=$(get_instance_ip pytorch-1 $zo)
echo "ssh -i ~/.ssh/$ssh_file shivkb@$ip -L 2222:localhost:8888"
