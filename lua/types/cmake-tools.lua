---@meta

---@alias cmake.Environment table<string,string|number|boolean>
---@alias cmake.Directory string|fun():string
---@alias cmake.Callback fun(result:cmake.Result)
---@alias cmake.OnExit fun(code:integer?,message?:string)
---@alias cmake.OnOutput fun(stdout:string|string[]|nil,stderr:string|string[]|nil)
---@alias cmake.CurrentContext fun():cmake.ProjectContext
---@alias cmake.Value string|number|boolean|cmake.Value[]|table<string,cmake.Value>

---@class cmake.TargetSettings
---@field args? string[]
---@field working_dir? string
---@field inherit_base_environment? boolean
---@field env? cmake.Environment

---@class cmake.Kit
---@field name string
---@field generator? string
---@field compilers? table<string,string>
---@field linker? string
---@field toolchainFile? string
---@field host_architecture? string
---@field target_architecture? string
---@field cmakeSettings? table<string,string|boolean|number>
---@field environmentSetupScript? string
---@field environmentVariables? cmake.Environment
---@field isScanned? boolean
---@field [string] cmake.Value

---@class cmake.ScanCommandResult
---@field code integer
---@field stdout? string
---@field stderr? string

---@class cmake.ScanOptions
---@field path? string
---@field is_windows? boolean
---@field notify? boolean
---@field run_command? fun(cmd:string[],on_exit:fun(res:cmake.ScanCommandResult))

---@class cmake.FileApiGenerator
---@field name string
---@field multiConfig boolean
---@field platform? string

---@class cmake.TargetReference
---@field name string
---@field jsonFile string

---@class cmake.Target
---@field name string
---@field type string
---@field nameOnDisk? string
---@field paths? {build:string,source:string}
---@field artifacts? {path:string}[]
---@field sources? {path:string}[]
---@field sourceGroups? {name:string,sourceIndexes:integer[]}[]

---@class cmake.Source
---@field path string
---@field name string
---@field type string
---@field display_name string

---@class cmake.TargetList
---@field targets string[]
---@field display_targets string[]
---@field paths string[]
---@field abs_paths string[]
---@field sources? cmake.Source[]

---@class cmake.DapConfig
---@field name? string
---@field type? string
---@field request? string
---@field program? string
---@field cwd? string
---@field args? string[]
---@field env? cmake.Environment
---@field initCommands? fun():string[]
---@field [string] cmake.Value|fun():string[]

---@class cmake.TerminalOptions
---@field name? string
---@field prefix_name? string
---@field split_direction? "horizontal"|"vertical"
---@field split_size? integer
---@field single_terminal_per_instance? boolean
---@field single_terminal_per_tab? boolean
---@field keep_terminal_static_location? boolean
---@field auto_resize? boolean
---@field start_insert? boolean
---@field focus? boolean
---@field do_not_add_newline? boolean
---@field use_shell_alias? boolean
---@field close_on_exit? boolean

---@class cmake.QuickfixOptions
---@field show? "always"|"only_on_error"
---@field position? string
---@field size? integer
---@field encoding? string
---@field auto_close_when_success? boolean
---@field efm? string|string[]

---@class cmake.ToggletermOptions
---@field direction? "horizontal"|"vertical"|"tab"|"float"
---@field close_on_exit? boolean
---@field auto_scroll? boolean
---@field scroll_on_error? boolean
---@field auto_focus? boolean
---@field focus_on_error? boolean
---@field singleton? boolean

---@class cmake.OverseerTask
---@field name? string
---@field start? fun(self:cmake.OverseerTask)
---@field stop? fun(self:cmake.OverseerTask)

---@class cmake.OverseerOptions
---@field new_task_opts? table<string,cmake.Value?>
---@field on_new_task? fun(task:cmake.OverseerTask)

---@alias cmake.BackendOptions cmake.TerminalOptions|cmake.QuickfixOptions|cmake.ToggletermOptions|cmake.OverseerOptions
---@class cmake.BackendConfig
---@field name string
---@field opts cmake.BackendOptions
---@field default_opts? table<string,cmake.BackendOptions>

---@class cmake.Backend
---@field run fun(cmd:string,env_script:string,env:cmake.Environment,args:string[],cwd:string,opts:cmake.BackendOptions,on_exit:cmake.OnExit,on_output:cmake.OnOutput)
---@field show fun(opts:cmake.BackendOptions)
---@field close fun(opts:cmake.BackendOptions)
---@field stop fun(opts:cmake.BackendOptions)
---@field has_active_job fun(opts:cmake.BackendOptions):boolean
---@field is_installed fun():boolean|string

---@class cmake.SetupOptions
---@field cmake_command? string
---@field ctest_command? string
---@field ctest_extra_args? string[]
---@field ctest_show_labels? boolean
---@field cmake_use_preset? boolean
---@field cmake_regenerate_on_save? boolean
---@field cmake_generate_options? string[]
---@field cmake_build_options? string[]
---@field cmake_show_disabled_build_presets? boolean
---@field cmake_build_directory? cmake.Directory
---@field cmake_compile_commands_options? {action?: "soft_link"|"copy"|"lsp"|"none",target?:cmake.Directory}
---@field cmake_kits_path? string
---@field cmake_quickstart_template_dir? string
---@field cmake_variants_message? {short?:{show:boolean},long?:{show:boolean,max_length?:integer}}
---@field cmake_dap_configuration? cmake.DapConfig
---@field cmake_executor? cmake.BackendOverrides
---@field cmake_runner? cmake.BackendOverrides
---@field cmake_notifications? {runner?:{enabled:boolean},executor?:{enabled:boolean},spinner?:string[],refresh_rate_ms?:integer}
---@field cmake_virtual_text_support? boolean
---@field cmake_use_scratch_buffer? boolean

---@class cmake.BackendOverrides
---@field name? string
---@field opts? cmake.BackendOptions
---@field default_opts? table<string,cmake.BackendOptions>
