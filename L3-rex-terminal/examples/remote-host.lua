-- Generic placeholder example: declare a remote Rex Server from the local Mac.
-- Copy this block into your own Rex init.lua and replace "remote-host" with
-- the SSH alias for that machine. Endpoints are tried in the order given.
rex.host{
  label = "remote-host",
  endpoints = { "ssh://remote-host" },
}
