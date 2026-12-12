{* The "block this address" and "allow this address" buttons beside a
   sender in the mail viewer. addr is the address, or a From line holding
   one, already escaped for HTML; n makes the form names unique. After the
   address is added, wblist.php returns to the message. *}
{form action="wblist.php$sid" name="block`$n`"}
<input type="hidden" name="action" value="addblock">
<input type="hidden" name="newaddr" value="{$addr}">
<input type="hidden" name="view_id" value="{$id}">
<input type="hidden" name="view_type" value="{$cache_type}">
<button type="submit" class="btn btn-small">{$lang.link_blacklist}</button>
</form>
{form action="wblist.php$sid" name="allow`$n`"}
<input type="hidden" name="action" value="addallow">
<input type="hidden" name="newaddr" value="{$addr}">
<input type="hidden" name="view_id" value="{$id}">
<input type="hidden" name="view_type" value="{$cache_type}">
<button type="submit" class="btn btn-small">{$lang.link_whitelist}</button>
</form>
