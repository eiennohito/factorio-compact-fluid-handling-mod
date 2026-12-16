-- Data stage entry point for Compact Fluid Handling.

require("prototypes.entities")
require("prototypes.items_recipes_tech")

require("compat.init").run_hook("on_data", { shared = require("shared") })
