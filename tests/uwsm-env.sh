#!/bin/sh
# Run against the staged UWSM loader with no live preloader hooks.
set -eu
unset IN_UWSM_ENV_PRELOADER QT_QPA_PLATFORMTHEME QT_STYLE_OVERRIDE GTK_THEME
loader=./integrations/desktop/uwsm-loader
(
    . "$loader"
    sh -ec 'test "$QT_QPA_PLATFORMTHEME" = gtk3 && test "$QT_STYLE_OVERRIDE" = Fusion && test -z "${GTK_THEME+set}"'
)
(
    export QT_QPA_PLATFORMTHEME=qt6ct
    . "$loader"
    test "$QT_QPA_PLATFORMTHEME" = qt6ct
    test -z "${QT_STYLE_OVERRIDE+set}"
)
(
    export QT_STYLE_OVERRIDE=Private
    . "$loader"
    test "$QT_STYLE_OVERRIDE" = Private
    test -z "${QT_QPA_PLATFORMTHEME+set}"
)
