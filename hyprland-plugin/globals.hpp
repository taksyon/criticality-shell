// hyprland-plugin/globals.hpp
#pragma once

#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/values/types/ColorValue.hpp>
#include <hyprland/src/config/values/types/FloatValue.hpp>
#include <hyprland/src/config/values/types/IntValue.hpp>
#include <hyprland/src/config/values/types/StringValue.hpp>

inline HANDLE PHANDLE = nullptr;

// plugin:crit_scram:<name>, made in main.cpp (which documents each)
inline SP<Config::Values::CIntValue>    g_enabled, g_duration, g_fade, g_hold, g_announce;
inline SP<Config::Values::CFloatValue>  g_closeAt;

inline SP<Config::Values::CFloatValue>  g_intensity, g_static, g_split, g_shear, g_collapse, g_collapseAt, g_backAlpha;
inline SP<Config::Values::CColorValue>  g_colGlow, g_colSplitA, g_colSplitB, g_colBack;

inline SP<Config::Values::CStringValue> g_caption, g_font;
inline SP<Config::Values::CIntValue>    g_captionSize, g_captionBlink, g_captionPadding;
inline SP<Config::Values::CFloatValue>  g_captionAt, g_plateAlpha;
inline SP<Config::Values::CColorValue>  g_colCaption, g_colPlate;

inline SP<Config::Values::CIntValue>    g_minSize, g_ignoreChildren;
inline SP<Config::Values::CStringValue> g_ignoreClass, g_ignoreTitle;

// plugin:crit_focus:<name> (FocusLeave.cpp)
inline SP<Config::Values::CIntValue>    g_floatLeave;

// plugin:crit_palm:<name> (PalmGuard.cpp)
inline SP<Config::Values::CIntValue>    g_palmEnabled, g_palmPen, g_palmPenGrace, g_palmClusterMs;
inline SP<Config::Values::CFloatValue>  g_palmReach, g_palmCluster;

// plugin:crit_shape:<name> (Shape.cpp)
inline SP<Config::Values::CIntValue>    g_shapeEnabled, g_shapeDraw, g_shapeInput, g_shapeShadow, g_shapeClip, g_shapeOnTiled, g_shapeOnMaximized, g_shapeDebug;
