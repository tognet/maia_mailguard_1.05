{* Rows of the table of spam rules a message matched, in the mail viewer:
   the rows of $spamreport_rows from number "from" up to, not including,
   number "to" (counting from 0). *}
<table class="rules">
<thead>
<tr><th scope="col" class="rule-score">{$lang.header_spam_score}</th><th scope="col">{$lang.header_explanation}</th><th scope="col" class="rule-name">{$lang.header_rule_triggered}</th></tr>
</thead>
<tbody>
{foreach from=$spamreport_rows item=rule name=rules}
{if $smarty.foreach.rules.index >= $from && $smarty.foreach.rules.index < $to}
<tr>
<td class="rule-score">{$rule.rule_score}</td>
<td>{if $rule.description|strlen > 0}{$rule.description}{else}{$lang.text_no_description}{/if}</td>
<td class="rule-name">{$rule.rule_name|escape:'html':'UTF-8'}</td>
</tr>
{/if}
{/foreach}
</tbody>
</table>
