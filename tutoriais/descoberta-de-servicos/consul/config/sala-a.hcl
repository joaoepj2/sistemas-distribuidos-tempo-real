service {
  name = "painel"
  id = "sala-a"
  address = "172.29.74.11"
  port = 8080
  check {
    # O HTTP testa se a página realmente responde.
    http = "http://172.29.74.11:8080/"
    interval = "2s"
    timeout = "1s"
  }
}
