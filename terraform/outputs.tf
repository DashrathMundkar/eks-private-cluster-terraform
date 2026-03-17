/*output "cluster_endpoint" {
  description = "EKS cluster endpoint"
  value       = aws_eks_cluster.eks_cluster.endpoint
}*/

output "aws_instance_ip" {
  description = "IP address of the bastion instance"
  value       = aws_instance.bastion.public_ip
}

output "key_pair" {
  description = "Key pair name for SSH access to the bastion host"
  value       = "eks-bastion-key" # Replace with your actual key pair name

}