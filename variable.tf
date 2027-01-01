#-------------------------------------------------------------
# general tags
#-------------------------------------------------------------

variable "environment" {
  description = "to tag all the resources with an environment"
  type        = string
  default     = "dev"
}

variable "managedby" {
  description = "to tag all the resources managed by terraform"
  type        = string
  default     = "terraform"
}

#-------------------------------------------------------------
# s3
#-------------------------------------------------------------

variable "bucket_main" {
  description = "s3 bucket containing the index file and images"
  type        = string
}

#-------------------------------------------------------------
# cloudfront
#-------------------------------------------------------------

variable "root_domain" {
  description = "root domain of the public hosted zone, also the domain of the website"
  type        = string
}

variable "api_sub_domain" {
  description = "fixed domain of the api, so its url never changes"
  type        = string
}


#-------------------------------------------------------------
# lambda
#-------------------------------------------------------------

variable "lambda_execution_role_arn" {
  description = "arn of the manually created iam role for the lambda function"
  type        = string
  sensitive   = true
}

