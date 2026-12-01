variable "yourname" {
  type = string
}
 
variable "location" {
  description = "Azure region for target resources. Choose a region close to your AWS region."
  type        = string
  default     = "East US"
}
 
variable "tags" {
  type = map(string)
  default = {
    project    = "azure-migrate-lab"
    managed_by = "terraform"
  }
}

variable "appliance_admin_password" {
  description = "Admin password for the appliance VM."
  type        = string
  sensitive   = true
}

variable "my_ip" {
  description = "Your public IP in CIDR form (x.x.x.x/32). RDP is only allowed from here."
  type        = string
}

variable "replication_admin_password" {
  description = "Admin password for the replication appliance VM."
  type        = string
  sensitive   = true
}

variable "aws_source_ip" {
  description = "Public IP of the AWS source server in CIDR form (x.x.x.x/32). Replication traffic is only allowed from here."
  type        = string
}