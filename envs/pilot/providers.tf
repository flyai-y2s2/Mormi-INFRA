terraform {
  required_version = "1.16.6"

  required_providers {
    ncloud = {
      source  = "NaverCloudPlatform/ncloud"
      version = "4.0.7"
    }
  }
}

provider "ncloud" {
  region      = "KR"
  support_vpc = true
}
