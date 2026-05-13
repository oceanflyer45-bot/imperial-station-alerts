fx_version 'cerulean'
game 'gta5'

name 'imperial-station-alerts'
author 'imperial-station-alerts contributors'
description 'Bridge between ImperialCAD and Inferno Station Alert. Listens for ImperialCAD call events and forwards them to inferno-station-alert as station alerts.'
version '0.1.0'
repository 'https://github.com/imperial-station-alerts/imperial-station-alerts'

shared_script 'config.lua'

server_scripts {
    'server/util.lua',
    'server/bridge.lua',
}

dependencies {
    '/server:5848',
    'ImperialCAD',
    'inferno-station-alert',
}

lua54 'yes'
