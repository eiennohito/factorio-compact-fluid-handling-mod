---@meta
-- Central LuaCATS type definitions for Compact Fluid Handling.
-- Zero runtime code; indexed automatically by lua-language-server across the mod.

---@alias CFH.ConnectorKind "gtu" | "utu"
---@alias CFH.FlowControlKind "pump" | "valve"
---@alias CFH.Stage "settings" | "data" | "control"
---@alias CFH.BitMask integer
---@alias CFH.QualityInput string | LuaQualityPrototype | { name?: string } | nil

---@class CFH.ColorRGBA
---@field r? number
---@field g? number
---@field b? number
---@field a? number
---@field [1]? number
---@field [2]? number
---@field [3]? number
---@field [4]? number

---@class CFH.CompatEnv
---@field stage CFH.Stage
---@field mods table<string, string>
---@field settings table<string, ModSetting>?

---@class CFH.KitExtraItem
---@field name string
---@field count integer

---@class CFH.RecipeIngredientSpec
---@field type string
---@field name string
---@field amount number

---@class CFH.RecipeSpec
---@field energy_required? number
---@field ingredients CFH.RecipeIngredientSpec[]
---@field enabled? boolean
---@field category? string
---@field categories? string[]
---@field order? string
---@field subgroup? string
---@field hide_from_player_crafting? boolean
---@field allow_productivity? boolean
---@field additional_categories? string[]
---@field results? table[]
---@field surface_conditions? table[]

---@class CFH.TechSpec
---@field name string
---@field prerequisites? string[]
---@field unit? table
---@field research_trigger? table
---@field effects? table[]
---@field order? string
---@field enabled? boolean
---@field essential? boolean
---@field icons? table[]
---@field icon? string
---@field icon_size? integer
---@field localised_name? LocalisedString
---@field localised_description? LocalisedString
---@field ignore_tech_cost_multiplier? boolean
---@field extra_unlocks? string[]

---@class CFH.PackDefaults
---@field pipe_subgroup string
---@field pump_subgroup string
---@field valve_subgroup string
---@field recipe_categories? string[]
---@field guide_order_prefix? string
---@field default_guide_category string
---@field hidden_item_subgroups table<string, boolean>
---@field kit_extra_items CFH.KitExtraItem[]
---@field patch_non_pipe_entities boolean
---@field cross_tier_categories? string[]
---@field native_pipe_tier_isolation? boolean

---@class CFH.RawPackDefaults
---@field pipe_subgroup? string
---@field pump_subgroup? string
---@field valve_subgroup? string
---@field recipe_categories? string[]
---@field guide_order_prefix? string
---@field default_guide_category? string
---@field hidden_item_subgroups? table<string, boolean>
---@field kit_extra_items? CFH.KitExtraItem[]
---@field patch_non_pipe_entities? boolean
---@field cross_tier_categories? string[]
---@field native_pipe_tier_isolation? boolean

---@class CFH.TierConfig
---@field id string
---@field label? string
---@field order? string
---@field item_order? string
---@field gtu_item_order? string
---@field utu_item_order? string
---@field gtu_order_suffix? string
---@field utu_order_suffix? string
---@field subgroup? string
---@field stack_size? integer
---@field source_pipe string
---@field regular_pipe_item string
---@field regular_pipe_entity? string
---@field connection_category? string
---@field owns_source_pipes? boolean
---@field owned_pipes? string[]
---@field owned_ug_pipes? string[]
---@field gtu_distance integer
---@field utu_distance integer
---@field volume? number
---@field max_health? number
---@field next_tier? string
---@field plate_tint CFH.ColorRGBA
---@field trim_tint CFH.ColorRGBA
---@field arrow_tint CFH.ColorRGBA
---@field tech_name? string
---@field unlock_in_tech? string
---@field tech? CFH.TechSpec
---@field gtu_recipe? CFH.RecipeSpec
---@field utu_recipe? CFH.RecipeSpec
---@field recipes? { gtu?: CFH.RecipeSpec, utu?: CFH.RecipeSpec }
---@field reskin? table
---@field reskins? table
---@field localised_name_prefix? string
---@field gtu_localised_name? LocalisedString
---@field utu_localised_name? LocalisedString
---@field gtu_localised_description? LocalisedString
---@field utu_localised_description? LocalisedString
---@field se_allow_in_space? boolean
---@field tier_number? integer
---@field surface_conditions? table[]
---@field mining_time? number
---@field fast_replaceable_group? string
---@field heating_energy? string
---@field source_pipe_tint? CFH.ColorRGBA
---@field pit_pipe_tint? CFH.ColorRGBA

---@class CFH.ValveConfig
---@field id string
---@field name string
---@field tier_id string
---@field mode "one-way" | "overflow" | "top-up"
---@field threshold? number
---@field source_valve? string
---@field regular_pipe_name? string
---@field distance? integer
---@field volume? number
---@field max_health? number
---@field default_flow_rate? number
---@field connection_category? string
---@field plate_tint CFH.ColorRGBA
---@field trim_tint CFH.ColorRGBA
---@field subgroup? string
---@field item_order? string
---@field entity_order? string
---@field stack_size? integer
---@field unlock_in_tech? string
---@field recipe? CFH.RecipeSpec
---@field localised_name? LocalisedString
---@field desc_key? string
---@field se_allow_in_space? boolean
---@field register_valves_lib? boolean
---@field reskin? table
---@field reskins? table

---@class CFH.PumpConfig
---@field id string
---@field name string
---@field tier_id string
---@field source_pump? string
---@field gauge_base? string
---@field regular_pipe_name? string
---@field distance? integer
---@field volume? number
---@field max_health? number
---@field pumping_speed? number
---@field energy_usage? string
---@field connection_category? string
---@field plate_tint CFH.ColorRGBA
---@field trim_tint CFH.ColorRGBA
---@field subgroup? string
---@field item_order? string
---@field entity_order? string
---@field stack_size? integer
---@field next_upgrade? string
---@field unlock_in_tech? string
---@field recipe? CFH.RecipeSpec
---@field localised_name? LocalisedString
---@field se_allow_in_space? boolean
---@field reskin? table
---@field reskins? table
---@field sync_from_source? boolean
---@field sync_extent_pipe? string
---@field energy_source? table

---@class CFH.RawPackConfig
---@field defaults? CFH.RawPackDefaults
---@field tiers CFH.TierConfig[]
---@field valves? CFH.ValveConfig[]
---@field pumps? CFH.PumpConfig[]

---@class CFH.PackConfig
---@field defaults CFH.PackDefaults
---@field tiers CFH.TierConfig[]
---@field tier_map table<string, CFH.TierConfig>
---@field valves CFH.ValveConfig[]
---@field pumps CFH.PumpConfig[]

---@class CFH.HookContext
---@field pack CFH.CompatPack
---@field config CFH.PackConfig
---@field env CFH.CompatEnv
---@field [string] any

---@class CFH.CompatPack
---@field id string
---@field name? string
---@field priority number
---@field features? { has_ug_valve?: boolean, native_pipe_tier_isolation?: boolean }
---@field matches fun(env: CFH.CompatEnv): boolean
---@field build fun(env: CFH.CompatEnv): CFH.RawPackConfig
---@field register_settings? fun(env: CFH.CompatEnv, mod_settings: table[])
---@field on_data? fun(ctx: CFH.HookContext)
---@field on_data_updates? fun(ctx: CFH.HookContext)
---@field on_data_final_fixes? fun(ctx: CFH.HookContext)

---@class CFH.CanonicalEntry
---@field dir defines.direction
---@field local_mask CFH.BitMask

---@class CFH.ParsedEntity
---@field tier string
---@field kind CFH.ConnectorKind
---@field mask CFH.BitMask
---@field is_auto boolean
---@field is_preview boolean
---@field is_bp boolean
---@field is_down_shift? boolean

---@class CFH.ParsedItem
---@field tier string
---@field kind CFH.ConnectorKind
---@field is_auto boolean
---@field mask? CFH.BitMask
---@field user_item string

---@class CFH.FlowControlVariant
---@field name string
---@field cv_name string
---@field gauge_base? string
---@field in_cat string
---@field out_cat string
---@field is_canonical boolean

---@class CFH.FlowControlSpec
---@field id? string
---@field base_name string
---@field kind CFH.FlowControlKind
---@field distance integer
---@field tier string
---@field gauge_base? string
---@field in_cat string
---@field out_cat string
---@field cross_tier boolean
---@field is_canonical boolean
---@field is_cv boolean

---@class CFH.FlowControlItemSpec
---@field auto string
---@field real string
---@field kind CFH.FlowControlKind
---@field distance integer
---@field tier string
---@field cross_tier boolean

---@class CFH.ProtoUgPort
---@field dir defines.direction
---@field dist integer
---@field cat string
---@field cats? string[]

---@class CFH.ProtoMeta
---@field is_cfh boolean
---@field parsed? CFH.ParsedEntity
---@field tier? string
---@field kind? CFH.ConnectorKind
---@field mask? CFH.BitMask
---@field cat? string
---@field reach? integer
---@field mirror_sensitive? boolean
---@field is_single_fb boolean
---@field is_plain_pipe? boolean

---@class CFH.GaugePumpMeta
---@field cv string
---@field side "in" | "out"
---@field spec CFH.FlowControlSpec

---@class CFH.CursorInfo
---@field tier string
---@field kind CFH.ConnectorKind
---@field is_auto boolean
---@field mask? CFH.BitMask
---@field user_item string
---@field quality? string

---@class CFH.CursorState
---@field last_pos? MapPosition
---@field dir? defines.direction
---@field mirrored? boolean
---@field quality? string

---@class CFH.ReplacedConnector
---@field tier string
---@field kind CFH.ConnectorKind
---@field dir defines.direction
---@field pos? MapPosition
---@field wmask CFH.BitMask
---@field old_local_mask CFH.BitMask
---@field old_cost integer
---@field health_ratio number
---@field quality string
---@field was_ghost boolean
---@field tick uint

---@class CFH.FluidCache
---@field by_uid table<uint, string | false>
---@field by_seg table<uint, string | false>
---@field planned_by_uid? table<uint, string | false>
---@field planned_visiting? table<uint, boolean>
---@field graph? table<string | integer, table>

---@class CFH.WireSnapshotEntry
---@field cid defines.wire_connector_id
---@field target_entity LuaEntity
---@field target_cid defines.wire_connector_id
---@field origin defines.wire_origin

---@class CFH.FluidSnapshotPeer
---@field entity LuaEntity
---@field index integer

---@class CFH.FluidSnapshotEntry
---@field index integer
---@field name string
---@field amount number
---@field temperature? number
---@field seg_before_amount? number
---@field peers? CFH.FluidSnapshotPeer[]

---@class CFH.SingleFluidBoxCBSnapshot
---@field circuit_exclusive_mode_of_operation? defines.control_behavior.single_fluid_box.exclusive_mode
---@field read_temperature? boolean
---@field temperature_signal? SignalID

---@class CFH.WireAndCBSnapshot
---@field wires? CFH.WireSnapshotEntry[]
---@field cb? CFH.SingleFluidBoxCBSnapshot

---@class CFH.PumpStateSnapshot
---@field has_cb? boolean
---@field fluid_filter? string
---@field circuit_enable_disable? boolean
---@field circuit_condition? CircuitConditionDefinition
---@field connect_to_logistic_network? boolean
---@field logistic_condition? CircuitConditionDefinition
---@field set_filter? boolean
---@field wires? CFH.WireSnapshotEntry[]
---@field was_one_way? boolean
---@field cycle_steps? integer

---@class CFH.ReplacedFlowControl
---@field is_ghost? boolean
---@field ghost_name? string
---@field real_name? string
---@field kind? CFH.FlowControlKind
---@field is_cv? boolean
---@field in_cat? string
---@field out_cat? string
---@field dir defines.direction
---@field pos? MapPosition
---@field pump_state? CFH.PumpStateSnapshot
---@field valve_threshold_override? number

---@class CFH.ScanOpposingResult
---@field entity LuaEntity
---@field distance? integer
---@field is_cfh boolean
---@field has_port boolean
---@field reach? integer
---@field cat? string
---@field cfh_info? CFH.ParsedEntity
---@field needs_adapt? boolean
---@field in_range boolean
---@field fluid_id? string
---@field wmask? CFH.BitMask

---@class CFH.AutoconnectTarget
---@field entity LuaEntity
---@field is_cfh boolean
---@field need_open_peer? boolean
---@field peer_bit? CFH.BitMask
---@field cfh_info? CFH.ParsedEntity
---@field needs_adapt? boolean
---@field distance? integer
---@field fluid_id? string
---@field pref_score? integer
---@field recent_rank? integer
---@field is_mid_span? boolean
---@field cat? string
---@field reach? integer

---@class CFH.AutoconnectCandidate
---@field dir defines.direction
---@field bit CFH.BitMask
---@field order_idx? integer
---@field target CFH.AutoconnectTarget
---@field peer_is_robot? boolean
---@field peer_item? string
---@field peer_qual? string
---@field peer_extra? integer

---@class CFH.RecentEntry
---@field key string
---@field surface_index uint
---@field pos MapPosition
---@field seq integer
---@field tick uint

---@class CFH.OverlayEntry
---@field valid? boolean
---@field destroy? fun(self: any)

---@class CFH.HoverLineEntry
---@field renders LuaRenderObject[]
---@field unit_number? uint
---@field target? LuaEntity

---@class CFH.UgPipeGuideInfo
---@field reach integer
---@field category string
---@field tier? string
---@field guide_tier? string

---@class CFH.HeldConnector
---@field tier? string
---@field guide_tier? string
---@field kind CFH.ConnectorKind | CFH.FlowControlKind | "ug_pipe"
---@field reach integer
---@field category? string
---@field cross_tier? boolean
---@field is_flow_control? boolean
---@field is_ug_pipe? boolean
---@field ug_pipe_autoconnect? boolean
---@field ug_pipe_name? string
---@field ug_collision_layers? string[]
---@field parsed? CFH.ParsedItem
---@field fc? CFH.FlowControlItemSpec

---@class CFH.GuideAnchor
---@field surface_index uint
---@field x number
---@field y number

---@class CFH.GuideDummyEntry
---@field entity LuaEntity
---@field name string
---@field dir defines.direction
---@field pos MapPosition
---@field tx? integer
---@field ty? integer

---@class CFH.GuideState
---@field dummies LuaEntity[]
---@field dummy_map? table<string, CFH.GuideDummyEntry>
---@field dummy_surface_index? uint
---@field dummy_force_index? uint | string
---@field anchor? CFH.GuideAnchor
---@field last_search_rad? number
---@field last_held_reach? integer
---@field last_held_key? string
---@field last_active_fluid? string | false
---@field crossing_renders? LuaRenderObject[]

---@class CFH.GuideSpec
---@field name string
---@field position MapPosition
---@field direction defines.direction
---@field length integer
---@field kind? string

---@class CFH.PendingGuideRefresh
---@field surface_index uint
---@field changed_pos? MapPosition
---@field tick uint

---@class CFH.GuideProfile
---@field [string] any

---@class CFH.MockActor : LuaPlayer
---@field _last_flying_text? table
---@field _destroy fun()

---@class CFH.TestContext
---@field surface LuaSurface
---@field player CFH.MockActor
---@field is_mock boolean
---@field t1 CFH.TierConfig
---@field t2 CFH.TierConfig
---@field t1_id string
---@field t2_id string
---@field reg_pipe string
---@field FLUID_A string
---@field FLUID_B string
---@field fluid_seg fun(ent: LuaEntity?): uint?
---@field count_connected_underground fun(entity: LuaEntity?): integer, string[]
---@field specs_for fun(specs: CFH.GuideSpec[], pos: MapPosition): table<defines.direction, integer>, integer
---@field make_mock_actor fun(opts?: table): CFH.MockActor
---@field sim_build fun(item_name: string, pos: MapPosition, dir?: defines.direction, mask_cursor?: CFH.BitMask, recent_set?: table<string, integer>, preferred_fluid?: string): LuaEntity?, string?, boolean?
---@field reset_case fun()
---@field teardown fun()

---@class CFH.TestCase
---@field name string
---@field description string
---@field run fun(ctx: CFH.TestContext): boolean, string?

---@class CFH.TestSuite
---@field name string
---@field description string
---@field cases CFH.TestCase[]

---@class CFH.TestResult
---@field suite string
---@field case string
---@field id string
---@field ok boolean
---@field detail? string

---@class CFH.Storage
---@field cursors? table<integer, CFH.CursorState>
---@field replaced? table<integer, CFH.ReplacedConnector>
---@field replaced_fc? table<integer, CFH.ReplacedFlowControl>
---@field guides? table<integer, CFH.GuideState>
---@field cv_pump_was_one_way? table<uint, boolean>
---@field cv_pump_cycle_steps? table<uint, integer>
---@field recent_placed? table<integer, CFH.RecentEntry[]>
---@field recent_seq? integer
---@field cursor_fluid? table<integer, string>
---@field cursor_tier? table<integer, string>
---@field cursor_item_key? table<integer, string | false>
---@field had_cursor_proxy? table<integer, boolean>
---@field pending_guide_refresh? table<integer, CFH.PendingGuideRefresh>
---@field overlays? table<uint, LuaRenderObject[]>
---@field overlays_by_pos? table<string, uint>
---@field overlay_pos_for_uid? table<uint, string>
---@field hover_lines? table<integer, CFH.HoverLineEntry>
---@field drag? any
---@field drag_debug? any
---@field pre_build? any

