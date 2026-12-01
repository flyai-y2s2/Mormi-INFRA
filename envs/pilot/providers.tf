terraform {
  required_version = "1.16.6"

  required_providers {
    ncloud = {
      source  = "NaverCloudPlatform/ncloud"
      version = "4.0.7"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }
}

provider "ncloud" {
  region      = "KR"
  support_vpc = true
}
