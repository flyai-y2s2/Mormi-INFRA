resource "ncloud_objectstorage_bucket" "models" {
  bucket_name = var.model_bucket_name
}

resource "ncloud_objectstorage_bucket_acl" "models" {
  bucket_name = ncloud_objectstorage_bucket.models.bucket_name
  rule        = "private"
}
