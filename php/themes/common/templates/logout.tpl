{include file="auth_head.tpl"}

<div class="card">
<p>{$lang.text_logged_out}</p>
</div>
<a class="btn btn-primary" href="login.php?prevlang={$display_language|escape:'url'}">{$lang.link_login}</a>

{include file="auth_foot.tpl"}
