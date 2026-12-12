{* One part of a message in the mail viewer. A multipart part only holds
   other parts, which have been through this template already. The
   content was cleaned in mime.php before it got here. *}
{if $contenttype|truncate:10:"" == "multipart/"}
{$messagepart}
{else}
<section class="mail-part">
<div class="mail-part-type">{$contenttype|escape:'html':'UTF-8'}</div>
<div class="paper">{$messagepart}</div>
</section>
{/if}
