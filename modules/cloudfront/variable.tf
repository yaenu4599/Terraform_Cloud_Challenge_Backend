#-------------------------------------------------------------
# general tags
#-------------------------------------------------------------

variable "general_tags" {
  description = "to add tags for each resource terraform manages"
  type        = map(string)
}

#-------------------------------------------------------------
# input
#-------------------------------------------------------------

variable "hosted_zone_root" {
  description = "id of the hosted zone the records are created in"
  type        = string
}

variable "main_bucket_regional_domain_name" {
  description = "regional domain name used as cloudfront origin"
  type        = string
}

variable "root_domain" {
  description = "root domain of the public hosted zone, also the domain of the website"
  type        = string
}

variable "api_sub_domain" {
  description = "domain of the api, the only address the content security policy lets the website call"
  type        = string
}




