variable "docker_host" {
  description = "Адрес локального Docker Engine из активного контекста"
  type        = string
}

variable "network_name" {
  description = "Имя учебной сети Docker для работ 18 и 19"
  type        = string
  default     = "ri-terraform-lab"
}

variable "notify_image" {
  description = "ID локального образа сервиса уведомлений"
  type        = string
}
