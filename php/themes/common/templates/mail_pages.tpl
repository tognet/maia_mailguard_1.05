{* For a mail list of more than one page: which of its items this page
   shows ("51–100 of 163") and links to the other pages. The first and last
   page and those next to the current one are named; the rest are left out. *}
{if $pages.total > 1}
<nav class="mail-pages">
<span class="mail-pages-range">{$page_from}–{$page_to} {$lang.text_of} {$page_total}</span>
{if $pages.current > 1}<a href="list-cache.php{$msid}cache_type={$cache_type}&amp;pageID={$pages.current - 1}" rel="prev">{$lang.link_prev}</a>{/if}
{for $n=1 to $pages.total}
{if $n == $pages.current}
<b aria-current="page">{$n}</b>
{elseif $n == 1 || $n == $pages.total || ($n >= $pages.current - 2 && $n <= $pages.current + 2)}
<a href="list-cache.php{$msid}cache_type={$cache_type}&amp;pageID={$n}">{$n}</a>
{elseif $n == $pages.current - 3 || $n == $pages.current + 3}
<span class="muted">…</span>
{/if}
{/for}
{if $pages.current < $pages.total}<a href="list-cache.php{$msid}cache_type={$cache_type}&amp;pageID={$pages.current + 1}" rel="next">{$lang.link_next}</a>{/if}
</nav>
{/if}
