{* The Welcome page: what is waiting in each mail list, the protection
   level, what has been blocked so far, and the way to empty the lists.
   $lists comes from mail_lists(): the lists whose checks are switched on
   or that hold something. *}
{include file="page_head.tpl" current="welcome"}
<main class="page welcome">
{if $message}<div class="notice" role="status">{$message}</div>{/if}
<h1>{$lang.text_welcome_greeting}</h1>
{if $firsttime}<div class="card welcome-first">{$lang.text_welcome_first_time}</div>{/if}
<section class="welcome-part">
<h2>{$lang.header_waiting}</h2>
{foreach from=$lists item=list}
<div class="waiting" data-list="{$list.type}">
<div class="waiting-count{if $list.count == 0} waiting-none{/if}">{$list.count}</div>
<div class="waiting-text">
<div class="waiting-title">{$list.title}</div>
<div class="muted">{if $list.count == 0}{$lang.text_nothing_waiting}{elseif $list.type == 'ham'}{$hamtext}{elseif $list.type == 'spam'}{$spamtext}{elseif $list.type == 'virus'}{$virustext}{elseif $list.type == 'attachment'}{$bannedtext}{else}{$headertext}{/if}</div>
</div>
{if $list.count > 0}
<a class="btn btn-primary" href="list-cache.php{$msid}cache_type={$list.type}">{if $list.type == 'ham'}{$lang.action_ham_cache}{elseif $list.type == 'spam'}{$lang.action_spam_cache}{elseif $list.type == 'virus'}{$lang.action_virus_cache}{elseif $list.type == 'attachment'}{$lang.action_banned_cache}{else}{$lang.action_header_cache}{/if}</a>
{/if}
</div>
{/foreach}
</section>
<div class="welcome-row">
<section class="card welcome-part">
<h2>{$lang.text_welcome_current_level} {$lang.radio_protection.$protection}</h2>
{form name="protectionlevel" action="welcome.php$sid"}
<div class="welcome-level">
<div class="seg" role="group" aria-label="{$lang.text_welcome_current_level|escape:'html':'UTF-8'}">
<label><input type="radio" name="protection_level" value="off"{if $protection == "off"} checked{/if}><span>{$lang.radio_protection.off}</span></label>
<label><input type="radio" name="protection_level" value="low"{if $protection == "low"} checked{/if}><span>{$lang.radio_protection.low}</span></label>
<label><input type="radio" name="protection_level" value="medium"{if $protection == "medium"} checked{/if}><span>{$lang.radio_protection.medium}</span></label>
<label><input type="radio" name="protection_level" value="high"{if $protection == "high"} checked{/if}><span>{$lang.radio_protection.high}</span></label>
</div>
<button type="submit" name="change_protection" value="1" class="btn">{$lang.button_change_protection}</button>
</div>
</form>
{if $protection == "custom"}<p class="muted">{$lang.text_welcome_custom_level}</p>{/if}
</section>
<section class="card welcome-part">
<h2>{$lang.header_blocked}</h2>
<ul class="welcome-blocked">
<li><b>{$spam_for_user}</b> {$lang.text_welcome_spam_blocked}</li>
<li><b>{$virus_for_user}</b> {$lang.text_welcome_virus_blocked}</li>
<li><b>{$spam_for_system}</b> {$lang.text_welcome_spam_blocked_system}</li>
<li><b>{$virus_for_system}</b> {$lang.text_welcome_virus_blocked_system}</li>
</ul>
</section>
</div>
{if $itemcount > 0}
<details class="welcome-delete">
<summary>{$lang.button_delete_all_items}</summary>
{form action="welcome.php$sid" name="cache"}
<input type="hidden" name="maxitemid" value="{$maxitemid}">
<p>{$lang.text_delete_all_confirm|sprintf:$itemcount}</p>
<button type="submit" name="delete_all_items" value="1" class="btn btn-spam">{$lang.button_delete_all_items}</button>
</form>
</details>
{/if}
</main>
{include file="page_foot.tpl"}
