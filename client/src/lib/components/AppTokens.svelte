<script lang="ts">
	import {
		deleteApiTokensTokenId,
		getApiTokens,
		postApiTokens
	} from '#lib/api/generated/client.ts';
	import type { AppToken } from '#lib/api/generated/model/index.ts';
	import { ok } from '#lib/api/ok.ts';
	import { isApp } from '#lib/app.ts';
	import Notice from '#lib/components/Notice.svelte';
	import Section from '#lib/components/Section.svelte';
	import { dateTimeLabel } from '#lib/format.ts';
	import { buttonClass, inputClass } from '#lib/ui/styles.ts';

	let { initial }: { initial: AppToken[] } = $props();

	let tokens = $derived(initial);
	let issued: string | undefined = $state();
	let refusal: string | undefined = $state();

	let command = $derived(
		issued &&
			`claude mcp add --transport http citadel ${window.location.origin}/api/mcp --header "Authorization: Bearer ${issued}"`
	);

	async function create(event: SubmitEvent) {
		event.preventDefault();
		const form = event.currentTarget as HTMLFormElement;
		const outcome = ok(await postApiTokens({ name: String(new FormData(form).get('name')) }));
		if (outcome.outcome === 'issued') {
			issued = outcome.token;
			refusal = undefined;
			form.reset();
			tokens = ok(await getApiTokens());
		} else {
			refusal = outcome.reason;
		}
	}

	async function revoke(tokenId: number) {
		tokens = ok(await deleteApiTokensTokenId(tokenId));
		// It may have been the one just shown.
		issued = undefined;
	}
</script>

<Section
	label="Apps"
	hint="The desktop and Android apps you signed in, and tokens for assistants that use Citadel's MCP server. Revoking one signs it out."
>
	<!-- The apps' requests carry their own token, and a token can't create others. -->
	{#if !isApp}
		<Notice message={refusal} />
		<form onsubmit={create} class="mb-3 flex flex-col gap-2 sm:flex-row">
			<input
				name="name"
				required
				aria-label="Token name"
				placeholder="Name a token for an assistant, e.g. Claude Code"
				class="{inputClass} flex-1"
			/>
			<button type="submit" class={buttonClass}>Create token</button>
		</form>
		{#if command}
			<div class="mb-3 rounded-md border border-hair px-3 py-2 text-sm">
				<p class="mb-1 text-muted">Shown only now:</p>
				<code class="mb-2 block break-all select-all">{issued}</code>
				<p class="mb-1 text-muted">To add Citadel to Claude Code:</p>
				<code class="block break-all select-all">{command}</code>
			</div>
		{/if}
	{/if}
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
				>
					Revoke
				</button>
			</li>
		{:else}
			<li class="text-sm text-muted">No apps signed in.</li>
		{/each}
	</ul>
</Section>
