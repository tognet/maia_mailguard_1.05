{* A mail list: unconfirmed non-spam, suspected spam, viruses, banned
   files or bad headers ($cache_type says which). Every row starts at the
   list's usual choice ($def_rb); the user changes the exceptions and
   confirms the page. The choices are plain radio buttons, so the page
   works without JavaScript; maia.js adds "set all", the filter and the
   running counts. *}
{include file="page_head.tpl" current="quarantine"}
{if $cache_type == 'ham' || $cache_type == 'spam'}{assign var="ham_label" value=$lang.button_ham}{else}{assign var="ham_label" value=$lang.button_deliver}{/if}
{if $def_rb == 'spam'}{assign var="default_label" value=$lang.button_spam}{elseif $def_rb == 'ham'}{assign var="default_label" value=$ham_label}{else}{assign var="default_label" value=$lang.button_delete}{/if}
<main class="page page-wide mail-page" data-list="{$cache_type}">
<div class="mail-top">
{include file="mail_tabs.tpl"}
{if $row}
<div class="mail-filter" data-needs-js>
<label for="mail-filter">{$lang.text_filter}</label>
<input type="search" id="mail-filter" data-mail-filter placeholder="{$lang.text_filter_hint|escape:'html':'UTF-8'}" autocomplete="off">
</div>
{/if}
</div>
{if $message}<div class="notice" role="status">{$message}</div>{/if}
{if $row}{include file="mail_pages.tpl"}{/if}
{form action="list-cache.php`$msid`cache_type=`$cache_type`" name="cache"}
<section class="mail-list">
<div class="mail-band">
<div class="mail-band-title">
<h1>{$header_text}</h1>
{if $row}<p>{$lang.text_list_hint|sprintf:$default_label}</p>{/if}
</div>
{if $row}
<div class="mail-band-tools" data-needs-js>
<span>{$lang.text_set_all}</span>
<button type="button" data-set-all="spam">{$lang.button_spam}</button>
<button type="button" data-set-all="ham">{$ham_label}</button>
<button type="button" data-set-all="delete">{$lang.button_delete}</button>
</div>
{/if}
</div>
{if $row}
<div class="mail-scroll">
<table class="mail-table{if $cache_type == 'virus' || $cache_type == 'attachment'} mail-table-named{/if}" data-default="{$def_rb}">
<thead>
<tr>
{if $cache_type == 'virus'}
<th scope="col" class="c-what">{$lang.text_virus}</th>
{elseif $cache_type == 'attachment'}
<th scope="col" class="c-what">{$lang.text_file_name}</th>
{else}
<th scope="col" class="c-what c-score"{if $sortby.column == 'score'} aria-sort="{if $sortby.score == 'xd'}ascending{else}descending{/if}"{/if}><a href="list-cache.php{$msid}cache_type={$cache_type}&amp;sort={$sortby.score}">{$lang.text_score}</a></th>
{/if}
<th scope="col" class="c-date"{if $sortby.column == 'received_date'} aria-sort="{if $sortby.date == 'dd'}ascending{else}descending{/if}"{/if}><a href="list-cache.php{$msid}cache_type={$cache_type}&amp;sort={$sortby.date}">{$lang.text_received}</a></th>
<th scope="col" class="c-from"{if $sortby.column == 'sender_email'} aria-sort="{if $sortby.from == 'fd'}ascending{else}descending{/if}"{/if}><a href="list-cache.php{$msid}cache_type={$cache_type}&amp;sort={$sortby.from}">{$lang.text_from}</a></th>
{if $need_to}
<th scope="col" class="c-to"{if $sortby.column == 'envelope_to'} aria-sort="{if $sortby.to == 'td'}ascending{else}descending{/if}"{/if}><a href="list-cache.php{$msid}cache_type={$cache_type}&amp;sort={$sortby.to}">{$lang.text_to}</a></th>
{/if}
<th scope="col" class="c-subject"{if $sortby.column == 'subject'} aria-sort="{if $sortby.subject == 'sd'}ascending{else}descending{/if}"{/if}><a href="list-cache.php{$msid}cache_type={$cache_type}&amp;sort={$sortby.subject}">{$lang.text_subject}</a></th>
<th scope="col" class="c-mark">{$lang.text_mark_as}</th>
</tr>
</thead>
<tbody>
{foreach from=$row item=item}
<tr id="row_{$item.id}">
{if $cache_type == 'virus'}
<td class="c-what">{$item.virus_name}</td>
{elseif $cache_type == 'attachment'}
<td class="c-what">{$item.file}</td>
{else}
<td class="c-what c-score">{if $item.score !== null && $item.score !== ''}<span title="{$item.score|escape:'html':'UTF-8'}">{$item.score|string_format:"%.1f"}</span>{/if}</td>
{/if}
<td class="c-date"><div class="clip" id="received_date{$item.id}">{$item.received_date|truncate:16:"":true|escape:'html':'UTF-8'}</div></td>
<td class="c-from"><div class="clip" title="{$item.sender_email|escape:'html':'UTF-8'}">{$item.sender_email|escape:'html':'UTF-8'}</div></td>
{if $need_to}
<td class="c-to"><div class="clip" title="{foreach from=$item.recipient_email item=recipient name=to}{$recipient|escape:'html':'UTF-8'}{if !$smarty.foreach.to.last}, {/if}{/foreach}">{foreach from=$item.recipient_email item=recipient name=to}{$recipient|escape:'html':'UTF-8'}{if !$smarty.foreach.to.last}, {/if}{/foreach}</div></td>
{/if}
<td class="c-subject"><div class="clip"><a href="view.php{$msid}id={$item.id}&amp;cache_type={$cache_type}" title="{$item.subject}">{$item.subject}</a></div></td>
<td class="c-mark"><div class="seg" role="group" aria-label="{$lang.text_mark_as|escape:'html':'UTF-8'}">
<label><input type="radio" name="cache_item[multiple][{$item.id}]" value="spam"{if $def_rb == 'spam'} checked{/if}><span>{$lang.button_spam}</span></label>
<label><input type="radio" name="cache_item[multiple][{$item.id}]" value="ham"{if $def_rb == 'ham'} checked{/if}><span>{$ham_label}</span></label>
<label><input type="radio" name="cache_item[multiple][{$item.id}]" value="delete"{if $def_rb == 'delete'} checked{/if}><span>{$lang.button_delete}</span></label>
</div></td>
</tr>
{/foreach}
</tbody>
</table>
</div>
{else}
<p class="mail-empty">{$lang.text_list_empty}</p>
{/if}
</section>
{if $row}
{include file="mail_pages.tpl"}
<div class="confirm-bar">
<div class="confirm-counts" data-needs-js aria-live="polite">
<span>{$lang.text_on_this_page}</span>
<span><b data-count="spam">0</b> {$lang.button_spam}</span>
<span><b data-count="ham">0</b> {$ham_label}</span>
<span><b data-count="delete">0</b> {$lang.button_delete}</span>
<span class="confirm-note" data-filter-note hidden>{$lang.text_filter_note}</span>
</div>
<div class="confirm-buttons">
<button type="reset" class="btn">{$lang.button_reset}</button>
{capture name="shown" assign="shown"}<span data-confirm-count>{$row|count}</span>{/capture}
<button type="submit" name="submit" value="confirm" class="btn btn-primary"><span>{$lang.button_confirm_items|sprintf:$shown}</span></button>
</div>
</div>
{/if}
</form>
</main>
{include file="page_foot.tpl"}
