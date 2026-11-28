locals {
  # Browsers wait 60s and the Next.js BE proxy 55s; keep the ALB idle timeout above both.
  lb_idle_timeout = 70
}

resource "ncloud_lb_target_group" "web" {
  name           = "mormi-pilot-web-tg"
  vpc_no         = ncloud_vpc.mormi.id
  protocol       = "HTTP"
  target_type    = "VSVR"
  port           = var.web_port
  algorithm_type = "RR"

  health_check {
    protocol       = "HTTP"
    http_method    = "GET"
    port           = var.web_port
    url_path       = var.web_health_check_path
    cycle          = 30
    up_threshold   = 2
    down_threshold = 2
  }
}

resource "ncloud_lb_target_group_attachment" "web" {
  target_group_no = ncloud_lb_target_group.web.id
  target_no_list  = [ncloud_server.web.id]
}

resource "ncloud_lb" "web" {
  name           = "mormi-pilot-alb"
  type           = "APPLICATION"
  network_type   = "PUBLIC"
  subnet_no_list = [ncloud_subnet.pilot["lb"].id]
  idle_timeout   = local.lb_idle_timeout
}

resource "ncloud_lb_listener" "https" {
  load_balancer_no     = ncloud_lb.web.id
  target_group_no      = ncloud_lb_target_group.web.id
  protocol             = "HTTPS"
  port                 = 443
  ssl_certificate_no   = var.ssl_certificate_no
  tls_min_version_type = "TLSV12"
  use_http2            = true
}

# Provider 4.0.7 has no listener redirect rule, so Nginx redirects HTTP to HTTPS.
resource "ncloud_lb_listener" "http" {
  load_balancer_no = ncloud_lb.web.id
  target_group_no  = ncloud_lb_target_group.web.id
  protocol         = "HTTP"
  port             = 80
}
