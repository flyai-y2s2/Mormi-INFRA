output "vpc_id" {
  description = "ID of the Mormi pilot VPC."
  value       = ncloud_vpc.mormi.id
}
