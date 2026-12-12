<!DOCTYPE html>
{* The top of every page shown after login: banner, menu, and the tools
   beside them. A page includes it as
       {include file="page_head.tpl" current="welcome"}
   where current names the menu entry to mark (welcome, quarantine, stats,
   settings, wblist, admin or help), and ends with page_foot.tpl.
   Pages not yet moved to this set still use html_head.tpl. *}
<html lang="{$display_language|escape:'html':'UTF-8'}">
<head>
<meta charset="{$html_charset}">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{$banner_title|escape:'html':'UTF-8'}: {$lang.banner_subtitle}</title>
<meta http-equiv="Refresh" content="{$session_timeout}; url=logout.php">
<link rel="stylesheet" href="{$common_dir}css/base.css">
<link rel="stylesheet" href="{$template_dir}css/theme.css">
<link rel="shortcut icon" type="image/x-icon" href="favicon.ico">
<script src="{$common_dir}javascript/maia.js"></script>
</head>
<body>
{if !isset($current)}{assign var="current" value=""}{/if}
<div class="app">
<header class="app-head">
<div class="brand">
{if $use_logo}
{if $logo_url}<a class="brand-logo" href="{$logo_url|escape:'html':'UTF-8'}">{else}<span class="brand-logo">{/if}<img src="{$template_dir}{$logo_file|escape:'html':'UTF-8'}" alt="{$logo_alt_text|escape:'html':'UTF-8'}" width="{$logo_width}" height="{$logo_height}">{if $logo_url}</a>{else}</span>{/if}
{/if}
<div class="brand-title">{$banner_title|escape:'html':'UTF-8'}</div>
{if $showmenu && !$is_a_visitor}
<div class="brand-user">{$username|escape:'html':'UTF-8'}</div>
<button type="button" class="menu-toggle" data-menu-toggle aria-expanded="false">{$lang.button_menu}</button>
{/if}
</div>
{if $showmenu && !$is_a_visitor}
<nav class="menu" aria-label="{$lang.button_menu|escape:'html':'UTF-8'}">
<a href="welcome.php{$msid}"{if $current == "welcome"} aria-current="page"{/if}>{if $use_icons}{include file="icon.tpl" name="welcome"}{/if}{$lang.menu_welcome}</a>
<a href="list-cache.php{$msid}cache_type=spam"{if $current == "quarantine"} aria-current="page"{/if}>{if $use_icons}{include file="icon.tpl" name="quarantine"}{/if}{$lang.menu_quarantine}</a>
{if $enable_stats_tracking}
<a href="stats.php{$msid}"{if $current == "stats"} aria-current="page"{/if}>{if $use_icons}{include file="icon.tpl" name="stats"}{/if}{$lang.menu_stats}</a>
{/if}
<a href="settings.php{$msid}"{if $current == "settings"} aria-current="page"{/if}>{if $use_icons}{include file="icon.tpl" name="settings"}{/if}{$lang.menu_settings}</a>
<a href="wblist.php{$msid}"{if $current == "wblist"} aria-current="page"{/if}>{if $use_icons}{include file="icon.tpl" name="wblist"}{/if}{$lang.menu_whiteblacklist}</a>
{if $admin}
<a href="admindex.php{$msid}"{if $current == "admin"} aria-current="page"{/if}>{if $use_icons}{include file="icon.tpl" name="admin"}{/if}{$lang.menu_admin}</a>
{/if}
<a href="help.php{$msid}"{if $current == "help"} aria-current="page"{/if}>{if $use_icons}{include file="icon.tpl" name="help"}{/if}{$lang.menu_help}</a>
</nav>
{/if}
<div class="tools">
{include file="mode_switch.tpl"}
{if $showmenu && !$is_a_visitor}
<a class="logout" href="logout.php{$msid}">{if $use_icons}{include file="icon.tpl" name="logout"}{/if}{$lang.menu_logout}</a>
<div class="app-version">{$lang.text_version} {$MAIA_VERSION}</div>
{/if}
</div>
</header>
<div class="app-body">
