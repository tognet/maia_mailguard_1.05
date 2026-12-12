{* The allow/block list: a form to add a rule, the account's own rules with
   an Allow/Block control and Remove for each, and under them the rules of
   the domain's and the system's administrators, which cannot be changed
   here. Everything is a plain form post, so it works without the script;
   with it, the rules can be searched and long lists open in steps. *}
{include file="page_head.tpl" current="wblist"}
<main class="page wb">
{if $message}<div class="notice" role="status">{$message}</div>{/if}
<div class="wb-intro">
<h1>{$lang.menu_whiteblacklist}</h1>
<p class="muted">{$lang.text_wb_intro}</p>
</div>

<section class="card wb-add">
{form action="wblist.php$sid" name="wbadd"}
{* Enter in the address field presses a form's first button. That is this
   one, which adds nothing: the page asks for Allow or Block instead. *}
<button type="submit" name="action" value="choose" class="visually-hidden" tabindex="-1" aria-hidden="true">{$lang.text_submit_by_click|escape:'html':'UTF-8'}</button>
<label for="newaddr">{$lang.text_address_to_add}</label>
<div class="wb-add-row">
<input type="text" id="newaddr" name="newaddr" value="{$newaddr|escape:'html':'UTF-8'}" required maxlength="255" autocomplete="off" autocapitalize="none" spellcheck="false" placeholder="name@example.com, *@example.com">
<button type="submit" class="btn btn-ok" name="action" value="addallow">{$lang.text_allow}</button>
<button type="submit" class="btn btn-spam" name="action" value="addblock">{$lang.text_block}</button>
</div>
</form>
</section>

<section class="wb-rules"{if $show_user_table} data-wb-list data-wb-step="50" data-wb-showing="{$lang.text_showing|escape:'html':'UTF-8'}"{/if}>
<div class="wb-head">
<h2>{$lang.header_your_rules}</h2>
{if $show_user_table}
<div class="wb-tools" data-needs-js>
<label for="wbfind">{$lang.text_find}</label>
<input type="search" id="wbfind" data-wb-find placeholder="{$lang.header_address|escape:'html':'UTF-8'}" autocomplete="off" autocapitalize="none" spellcheck="false">
<div class="seg" role="group" aria-label="{$lang.header_rule|escape:'html':'UTF-8'}">
<label><input type="radio" name="wbshow" value="all" checked><span>{$lang.text_all} {$rows|@count}</span></label>
<label><input type="radio" name="wbshow" value="W"><span>{$lang.text_allowed} {$allowed_count}</span></label>
<label><input type="radio" name="wbshow" value="B"><span>{$lang.text_blocked} {$blocked_count}</span></label>
</div>
</div>
{/if}
</div>
{if $show_user_table}
{form action="wblist.php$sid" name="wbrules"}
<div class="card wb-card">
<table class="wb-table">
<thead>
<tr>
<th scope="col">{$lang.header_address}</th>
<th scope="col">{$lang.header_rule}</th>
<th scope="col"><span class="visually-hidden">{$lang.text_remove}</span></th>
</tr>
</thead>
<tbody>
{foreach from=$rows item=row}
{assign var="addr" value=$row.email|escape:'html':'UTF-8'}
<tr id="wb{$row.id}" data-rule="{$row.type}">
<td class="wb-addr">{$addr}</td>
<td class="wb-rule">
<div class="wb-seg" role="group" aria-label="{$lang.header_rule|escape:'html':'UTF-8'}">
{* The rule in force is the pressed button, which does nothing; the other
   one changes the rule. *}
<button {if $row.type == 'W'}type="button" aria-pressed="true"{else}type="submit" name="allow" value="{$row.id}" aria-pressed="false"{/if} aria-label="{$lang.text_allow|escape:'html':'UTF-8'}: {$addr}" data-rule="W">{$lang.text_allow}</button>
<button {if $row.type == 'B'}type="button" aria-pressed="true"{else}type="submit" name="block" value="{$row.id}" aria-pressed="false"{/if} aria-label="{$lang.text_block|escape:'html':'UTF-8'}: {$addr}" data-rule="B">{$lang.text_block}</button>
</div>
</td>
<td class="wb-remove"><button type="submit" class="btn btn-small" name="remove" value="{$row.id}" aria-label="{$lang.text_remove|escape:'html':'UTF-8'}: {$addr}">{$lang.text_remove}</button></td>
</tr>
{/foreach}
</tbody>
</table>
<p class="wb-note muted" data-wb-nomatch hidden>{$lang.text_no_match}</p>
<div class="wb-more" data-wb-more hidden>
<span class="muted" data-wb-count></span>
<button type="button" class="link-button">{$lang.link_show_more}</button>
</div>
</div>
</form>
{else}
<p class="card muted">{$lang.text_no_rules}</p>
{/if}
</section>

{if $show_domain_table || $show_system_table}
<div class="wb-readonly">
{if $show_domain_table}
<section class="card wb-set">
<h2>{$lang.header_domain_rules}</h2>
<p class="muted">{$lang.text_domain_rules_hint}</p>
{assign var="rule_count" value=$domain_rows|@count}
<table class="wb-table" data-wb-first="8" data-wb-all="{$lang.link_show_all|sprintf:$rule_count|escape:'html':'UTF-8'}">
<thead>
<tr>
<th scope="col">{$lang.header_address}</th>
{if $show_domain_column}<th scope="col">{$lang.header_domain}</th>{/if}
<th scope="col">{$lang.header_rule}</th>
</tr>
</thead>
<tbody>
{foreach from=$domain_rows item=row}
<tr>
<td class="wb-addr">{$row.email|escape:'html':'UTF-8'}</td>
{if $show_domain_column}<td class="wb-addr">{$row.domain|escape:'html':'UTF-8'}</td>{/if}
<td class="wb-rule"><span class="wb-chip" data-rule="{$row.type}">{if $row.type == 'W'}{$lang.text_allowed}{else}{$lang.text_blocked}{/if}</span></td>
</tr>
{/foreach}
</tbody>
</table>
</section>
{/if}
{if $show_system_table}
<section class="card wb-set">
<h2>{$lang.header_system_rules}</h2>
<p class="muted">{$lang.text_system_rules_hint}</p>
{assign var="rule_count" value=$system_rows|@count}
<table class="wb-table" data-wb-first="8" data-wb-all="{$lang.link_show_all|sprintf:$rule_count|escape:'html':'UTF-8'}">
<thead>
<tr>
<th scope="col">{$lang.header_address}</th>
<th scope="col">{$lang.header_rule}</th>
</tr>
</thead>
<tbody>
{foreach from=$system_rows item=row}
<tr>
<td class="wb-addr">{$row.email|escape:'html':'UTF-8'}</td>
<td class="wb-rule"><span class="wb-chip" data-rule="{$row.type}">{if $row.type == 'W'}{$lang.text_allowed}{else}{$lang.text_blocked}{/if}</span></td>
</tr>
{/foreach}
</tbody>
</table>
</section>
{/if}
</div>
{/if}
</main>
{include file="page_foot.tpl"}
