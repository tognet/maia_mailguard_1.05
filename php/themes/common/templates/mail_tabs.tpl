{* The mail lists as tabs, each with its number of items. $lists comes
   from mail_lists(); $cache_type is the list being looked at. *}
<nav class="tabs" aria-label="{$lang.menu_quarantine|escape:'html':'UTF-8'}">
{foreach from=$lists item=list}
<a class="tab" data-list="{$list.type}" href="list-cache.php{$msid}cache_type={$list.type}"{if $list.type == $cache_type} aria-current="page"{/if}>{$list.title}{if $list.count > 0} <span class="tab-count">{$list.count}</span>{/if}</a>
{/foreach}
</nav>
