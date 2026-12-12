{include file="auth_head.tpl"}

<form method="post" id="loginform" name="login" action="xlogin.php" class="card" data-server-time="{$server_timestamp}">
<h2>{$lang.banner_subtitle}</h2>
<input type="hidden" name="super" value="{$super|escape:'html':'UTF-8'}">
<input type="hidden" name="offset" value="0">
{if ! $display_language_is_default}
<input type="hidden" name="language" value="{$display_language|escape:'html':'UTF-8'}">
{/if}
<input type="hidden" name="charset" value="{$html_charset}">

{if ($auth_method=="pop3" && $routing_domain) || $auth_method=="ldap" || $auth_method=="exchange" || $auth_method=="sql" || $auth_method=="internal" || $auth_method == "external"}
<div class="field">
<label for="login">{$lang.label_username}</label>
<input type="text" id="login" name="username" value="" autocomplete="username" autocapitalize="none" spellcheck="false" autofocus>
</div>
{else}
<div class="field">
<label for="login">{$lang.label_email}</label>
<input type="text" id="login" name="address" value="" inputmode="email" autocomplete="username" autocapitalize="none" spellcheck="false" autofocus>
</div>
{/if}

<div class="field">
<label for="pwd">{$lang.label_password}</label>
<input type="password" id="pwd" name="pwd" value="" autocomplete="current-password">
</div>

{if $auth_method=="exchange"}
{if $nt_domain}
<input type="hidden" name="domain" value="{$nt_domain|escape:'html':'UTF-8'}">
{else}
<div class="field">
<label for="domain">{$lang.label_nt_domain}</label>
<input type="text" id="domain" name="domain" value="" autocapitalize="none" spellcheck="false">
</div>
{/if}
{/if}

<button type="submit" name="submit" value="{$lang.button_login|escape:'html':'UTF-8'}" class="btn btn-primary">{$lang.button_login}</button>
</form>

{if $languages}
<nav class="auth-langs">
{foreach from=$languages key=key item=language}
<a href="login.php?lang={$key|escape:'url'}">{$language|escape:'html':'UTF-8'}</a>
{/foreach}
</nav>
{/if}

{include file="auth_foot.tpl"}
