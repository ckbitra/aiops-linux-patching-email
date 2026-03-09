variable "region" {
  default = "us-east-1"
}

variable "environment" {
  default = "lwr"
}

variable "enable_auto_execute" {
  default = true
}

variable "bedrock_model_id" {
  #default = "anthropic.claude-sonnet-4-6"
  default = "arn:aws:bedrock:us-east-1:104044935544:inference-profile/global.anthropic.claude-sonnet-4-5-20250929-v1:0"
}

variable "approver_email" {
  description = "Email address for patch approval"
  type        = string
  default     = "suresh.puram@centennial-tech.com"
}