package = "libgametest"
version = "1.0-1"
source = {
   url = "git+https://github.com/McTalian-WoW-Addons/LibGameTest-1.0.git"
}
dependencies = {
   "lua >= 5.1",
   "busted >= 2.2"
}
build = {
   type = "builtin",
   modules = {}
}
