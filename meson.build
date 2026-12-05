project(
    'wingpanel-indicator-salayatana',
    'vala', 'c',
    version: '0.2.0',
    meson_version: '>= 0.58.0'
)

add_project_arguments('-DGETTEXT_PACKAGE="wingpanel-indicator-salayatana"', language: 'c')

wingpanel_dep = dependency('wingpanel-9')
glib_dep = dependency('glib-2.0', version: '>= 2.40')
gio_dep = dependency('gio-2.0')
gio_unix_dep = dependency('gio-unix-2.0')
gmodule_dep = dependency('gmodule-2.0')
gee_dep = dependency('gee-0.8')
gtk_dep = dependency('gtk4', version: '>= 4.6')
granite_dep = dependency('granite-7')

indicators_dir = wingpanel_dep.get_variable(pkgconfig: 'indicatorsdir')

sources = files(
    'src/Constants.vala',
    'src/DebugLog.vala',
    'src/IconUtil.vala',
    'src/MenuEntry.vala',
    'src/SniItem.vala',
    'src/SniHost.vala',
    'src/MenuView.vala',
    'src/TrayIndicator.vala',
    'src/Plugin.vala',
)

shared_module(
    'salayatana',
    sources,
    dependencies: [
        wingpanel_dep,
        glib_dep,
        gio_dep,
        gio_unix_dep,
        gmodule_dep,
        gee_dep,
        gtk_dep,
        granite_dep,
    ],
    install: true,
    install_dir: indicators_dir
)

# Loader test for the actual shared module (does not link the sources).
executable(
    'salayatana-module-test',
    ['tests/ModuleTest.vala'],
    dependencies: [
        wingpanel_dep,
        glib_dep,
        gio_dep,
        gio_unix_dep,
        gmodule_dep,
        gee_dep,
        gtk_dep,
        granite_dep,
    ],
    install: false
)

# A small development host: loads the built module and shows the indicators
# without installing anything into /usr/lib/wingpanel-9.
executable(
    'salayatana-test-host',
    ['tests/TestHost.vala'] + sources,
    dependencies: [
        wingpanel_dep,
        glib_dep,
        gio_dep,
        gio_unix_dep,
        gmodule_dep,
        gee_dep,
        gtk_dep,
        granite_dep,
    ],
    install: false
)

test(
    'smoke',
    find_program('tests/smoke.sh'),
    args: [meson.current_build_dir()],
    timeout: 60,
)
