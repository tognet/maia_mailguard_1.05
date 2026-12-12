<!DOCTYPE html>
{* The top of the pages shown before login: login, logout and failed login.
   They end with auth_foot.tpl. *}
<html lang="{$display_language|escape:'html':'UTF-8'}">
<head>
<meta charset="{$html_charset}">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{$banner_title|escape:'html':'UTF-8'}: {$lang.banner_subtitle}</title>
<link rel="stylesheet" href="{$common_dir}css/base.css">
<link rel="stylesheet" href="{$template_dir}css/theme.css">
<link rel="shortcut icon" type="image/x-icon" href="favicon.ico">
<script src="{$common_dir}javascript/maia.js"></script>
</head>
<body>
<div class="auth">
<div class="auth-brand">
{if $logo_url}<a href="{$logo_url|escape:'html':'UTF-8'}">{/if}<img class="auth-logo" src="{$template_dir}{$logo_file|escape:'html':'UTF-8'}" alt="{$logo_alt_text|escape:'html':'UTF-8'}" width="{$logo_width}" height="{$logo_height}">{if $logo_url}</a>{/if}
<h1 class="auth-title">{$banner_title|escape:'html':'UTF-8'} <span class="auth-version">{$MAIA_VERSION}</span></h1>
<p class="auth-about">{$lang.about}</p>
</div>
<main class="auth-box">
