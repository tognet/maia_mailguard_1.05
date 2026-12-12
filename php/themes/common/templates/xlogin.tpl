{include file="auth_head.tpl"}

<div class="notice">
<p>{$lang.text_login_failed1} ( {$message|escape:'html':'UTF-8'} )</p>
<p><a href="login.php?lang={$display_language|escape:'url'}">{$lang.text_login_failed2}</a>{$lang.text_login_failed3}</p>
</div>

{include file="auth_foot.tpl"}
