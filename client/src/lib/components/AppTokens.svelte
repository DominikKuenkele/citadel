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
	<ul class="divide-y divide-hair">
		{#each tokens as token (token.tokenId)}
			<li class="flex items-center gap-2 py-2 text-sm">
				<span class="min-w-0 flex-1">{token.name}</span>
				<span class="text-xs text-muted">
					{token.lastSeenAt
						? `last seen ${dateTimeLabel(token.lastSeenAt)}`
						: `created ${dateTimeLabel(token.createdAt)}`}
				</span>
				<button
					type="button"
					aria-label="Revoke {token.name}"
					onclick={() => revoke(token.tokenId)}
					class="rounded border border-control px-2.5 py-1 text-xs text-muted hover:bg-raised"
					>Revoke</button
				>
			</li>
		{:else}
			<li class="text-sm text-muted">No apps signed in.</li>
		{/each}
	</ul>
</Section>
