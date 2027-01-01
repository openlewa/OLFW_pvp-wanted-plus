fx_version 'cerulean'
game 'gta5'

name 'pvp-wanted-plus'
author 'openlewa'
description 'Extended wanted escalation system up to level 10'
version '1.1.0'

lua54 'yes'
use_experimental_fxv2_oal 'yes'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua'
}

client_script 'client.lua'
