{* One menu icon, drawn as a line drawing in the colour of the text beside it.
   Use: {include file="icon.tpl" name="welcome"} *}
<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
{if $name == "welcome"}<path d="M3 11l9-8 9 8M5 10v10h14V10"></path>
{elseif $name == "quarantine"}<path d="M4 13l2-8h12l2 8M4 13v6h16v-6M4 13h5l1 2h4l1-2h5"></path>
{elseif $name == "stats"}<path d="M5 20V10M12 20V4M19 20v-7"></path>
{elseif $name == "settings"}<path d="M4 7h10M18 7h2M4 17h2M10 17h10M16 5v4M8 15v4"></path>
{elseif $name == "wblist"}<path d="M4 6h11M4 12h11M4 18h7M17 16l2 2 3-4"></path>
{elseif $name == "admin"}<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z"></path>
{elseif $name == "help"}<path d="M12 21a9 9 0 100-18 9 9 0 000 18zM9.5 9.5a2.5 2.5 0 114 2c-.8.6-1.5 1.1-1.5 2.2M12 17h.01"></path>
{elseif $name == "logout"}<path d="M10 5H5v14h5M14 8l4 4-4 4M18 12H9"></path>
{/if}</svg>
