{* The mail viewer: one message from a mail list, with what can be done
   with it. Each button acts at once and goes on to the next message of
   the list. $place says where the message stands in its list (see
   place_in_list() in cache.php): it gives Previous and Next and, where the
   window has room, the list's page beside the message. $ajax is set when
   an older theme's list asks for the viewer as a fragment; this template
   always gives a whole page. *}
{include file="page_head.tpl" current="quarantine"}
{if $cache_type == 'spam'}{assign var="usual" value="spam"}{elseif $cache_type == 'ham'}{assign var="usual" value="ham"}{else}{assign var="usual" value="delete"}{/if}
<main class="page mail-page{if !$error && $place} page-wide{/if}" data-list="{$cache_type}">
<div class="mail-top">
{include file="mail_tabs.tpl"}
</div>
{if $notice}<div class="notice" role="status">{$notice}</div>{/if}
{if $error}
<div class="notice" role="alert">{if $error == "error"}{$lang.error_unauthorized}{else}{$error}{/if}</div>
<p><a href="list-cache.php{$msid}cache_type={$cache_type}">{$lang.link_back_to_list}</a></p>
{else}
<div class="reader-box">
<div class="reader">
{if $place}
<aside class="reader-list">
<div class="reader-list-head">
<span>{foreach from=$lists item=list}{if $list.type == $cache_type}{$list.title}{/if}{/foreach}</span>
<span>{$place.from}–{$place.to} {$lang.text_of} {$place.total}</span>
</div>
{foreach from=$place.rows item=item}
<a class="reader-item" href="view.php{$msid}id={$item.id}&amp;cache_type={$cache_type}"{if $item.id == $id} aria-current="true"{/if}>
<span class="reader-item-top"><span class="clip">{$item.sender_email|escape:'html':'UTF-8'}</span><span class="reader-item-date">{$item.received_date|truncate:16:"":true|substr:5|escape:'html':'UTF-8'}</span></span>
<span class="reader-item-subject clip">{$item.subject}</span>
</a>
{/foreach}
</aside>
{/if}
<article class="card mail-view">
<div class="mail-view-nav">
{if $place}
<span class="mail-view-steps">
{if $place.previous}<a href="view.php{$msid}id={$place.previous}&amp;cache_type={$cache_type}" rel="prev">{$lang.link_prev}</a>{else}<span class="muted">{$lang.link_prev}</span>{/if}
{if $place.next}<a href="view.php{$msid}id={$place.next}&amp;cache_type={$cache_type}" rel="next">{$lang.link_next}</a>{else}<span class="muted">{$lang.link_next}</span>{/if}
<span class="muted">{$place.position} {$lang.text_of} {$place.total}</span>
</span>
{/if}
<a href="list-cache.php{$msid}cache_type={$cache_type}{if $place && $place.page > 1}&amp;pageID={$place.page}{/if}">{$lang.link_back_to_list}</a>
{if $raw}
<a href="view.php{$msid}id={$id}&amp;cache_type={$cache_type}">{$lang.link_view_decoded}</a>
{else}
<a href="view.php{$msid}id={$id}&amp;cache_type={$cache_type}&amp;raw=y">{$lang.link_view_raw}</a>
{/if}
</div>
{if !$raw}
<h1 class="mail-subject">{if isset($headers.subject)}{foreach from=$headers.subject item=subject}{$subject} {/foreach}{else}({$lang.text_no_subject}){/if}</h1>
{/if}
<div class="mail-meta">
{if !$raw && isset($headers.from)}
{foreach from=$headers.from item=from name=from}
<div class="mail-meta-row">
<div class="mail-meta-name">{$lang.text_from}</div>
<div class="mail-meta-value">{$from}</div>
{include file="mail_sender_buttons.tpl" addr=$from n="from`$smarty.foreach.from.index`"}
</div>
{/foreach}
{/if}
{if $sender_email != "" && $show_smtp_sender}
<div class="mail-meta-row">
<div class="mail-meta-name">{$lang.text_smtp_sender}</div>
<div class="mail-meta-value">{$sender_email|escape:'html':'UTF-8'}</div>
{include file="mail_sender_buttons.tpl" addr=$sender_email|escape:'html':'UTF-8' n="smtp"}
</div>
{/if}
{if !$raw && isset($headers.to)}
{foreach from=$headers.to item=to}
<div class="mail-meta-row">
<div class="mail-meta-name">{$lang.text_to}</div>
<div class="mail-meta-value">{$to}</div>
</div>
{/foreach}
{/if}
{if !$raw && isset($headers.date)}
{foreach from=$headers.date item=date}
<div class="mail-meta-row">
<div class="mail-meta-name">{$lang.text_received}</div>
<div class="mail-meta-value">{$date}</div>
</div>
{/foreach}
{/if}
</div>
{form action="view.php`$msid`id=`$id`&amp;cache_type=`$cache_type`" name="viewmail"}
<div class="mail-actions">
<button type="submit" name="cache_item[m][{$id}]" value="spam" class="btn{if $usual == 'spam'} btn-spam{/if}">{$lang.button_spam}</button>
<button type="submit" name="cache_item[m][{$id}]" value="ham" class="btn{if $usual == 'ham'} btn-ok{/if}">{if $cache_type == 'ham' || $cache_type == 'spam'}{$lang.button_ham}{else}{$lang.button_deliver}{/if}</button>
<button type="submit" name="cache_item[m][{$id}]" value="delete" class="btn{if $usual == 'delete'} btn-drop{/if}">{$lang.button_delete}</button>
<button type="submit" name="cache_item[m][{$id}]" value="resend" class="btn">{$lang.button_resend}</button>
</div>
</form>
{if $spamreport_rows}
<section class="score-box">
<div class="score-head">
<h2>{if $cache_type == 'spam'}{$lang.header_why_flagged}{else}{$lang.header_how_scored}{/if}</h2>
{if $score !== false}
<p>{$lang.text_score} <b>{$score|string_format:"%.1f"}</b>{if $spam_level !== false}. {$lang.text_your_spam_level|sprintf:$spam_level}{/if}</p>
{/if}
</div>
{if $score !== false}
<div class="meter" aria-hidden="true"><div class="meter-fill" style="width:{$score_percent}%"></div>{if $spam_level_percent !== false}<div class="meter-mark" style="left:{$spam_level_percent}%"></div>{/if}</div>
{/if}
{include file="mail_rules.tpl" from=0 to=4}
{if $spamreport_rows|count > 4}
<details>
<summary>{$lang.link_more_rules|sprintf:($spamreport_rows|count - 4)}</summary>
{include file="mail_rules.tpl" from=4 to=10000}
</details>
{/if}
</section>
{/if}
{if !$raw && isset($headers)}
<details class="mail-headers">
<summary>{$lang.link_toggle_header}</summary>
<table>
{foreach from=$headers key=name item=values}
{foreach from=$values item=value}
<tr><th scope="row">{$name|escape:'html':'UTF-8'}</th><td>{$value}</td></tr>
{/foreach}
{/foreach}
</table>
</details>
{/if}
<div class="mail-body">
{if $raw}<div class="paper">{$message}</div>{else}{$message}{/if}
</div>
</article>
</div>
</div>
{/if}
</main>
{include file="page_foot.tpl"}
