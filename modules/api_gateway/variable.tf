#-------------------------------------------------------------
# general tags
#-------------------------------------------------------------

variable "general_tags" {
  description = "to add tags for each resource terraform manages"
  type        = map(string)
}

variable "environment" {
  description = "to tag all the resources with an environment"
  type        = string
}

#-------------------------------------------------------------
# input
#-------------------------------------------------------------

variable "hosted_zone_root" {
  description = "id of the hosted zone the records are created in"
  type        = string
}

variable "lambda_invoke_arn" {
  description = "invoke arn of the lambda the api forwards requests to"
  type        = string
}

variable "allowed_origins" {
  description = "origins (website domains) allowed to call the api from the browser"
  type        = list(string)
}

variable "api_sub_domain" {
  description = "fixed domain of the api, so its url never changes"
  type        = string
}

