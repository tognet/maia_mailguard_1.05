{* The light / dark / auto buttons. javascript/maia.js makes them work and
   marks the one in use. *}
<div class="mode" role="group" aria-label="{$lang.text_color_mode|escape:'html':'UTF-8'}">
<button type="button" data-set-mode="light" aria-pressed="false">{$lang.text_mode_light}</button>
<button type="button" data-set-mode="dark" aria-pressed="false">{$lang.text_mode_dark}</button>
<button type="button" data-set-mode="auto" aria-pressed="true">{$lang.text_mode_auto}</button>
</div>
