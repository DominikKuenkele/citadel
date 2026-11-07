<script lang="ts">
	import { deleteApiTokensTokenId } from '#lib/api/generated/client.ts';
	import type { AppToken } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import Section from '#lib/components/Section.svelte';
	import { dateTimeLabel } from '#lib/format.ts';

	let { initial }: { initial: AppToken[] } = $props();

	let tokens = $derived(initial);

	async function revoke(tokenId: number) {
		tokens = ok(await deleteApiTokensTokenId(tokenId));
	}
</script>

<Section
	label="Apps"
	hint="The desktop and Android apps you signed in. Revoking one signs that device out."
>
	<ul class="divide-y divide-slate-100 dark:divide-slate-800">
		{#each tokens as token (token.tokenId)}
			<li class="flex items-center gap-2 py-2 text-sm">
				<span class="min-w-0 flex-1">{token.name}</span>
				<span class="text-xs text-slate-500 dark:text-slate-400"
					>created {dateTimeLabel(token.createdAt)}</span
				>
				<button
					type="button"
					aria-label="Revoke {token.name}"
					onclick={() => revoke(token.tokenId)}
					class="rounded border border-slate-300 dark:border-slate-700 px-2.5 py-1 text-xs text-slate-500 dark:text-slate-400 hover:bg-slate-50 dark:hover:bg-slate-800"
					>Revoke</button
				>
			</li>
		{:else}
			<li class="text-sm text-slate-500 dark:text-slate-400">No apps signed in.</li>
		{/each}
	</ul>
</Section>
