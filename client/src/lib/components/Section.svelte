<script lang="ts">
	import type { Snippet } from 'svelte';

	let { label, hint, children }: { label?: string; hint?: string; children: Snippet } = $props();
</script>

<section class="rounded-lg border border-line bg-surface p-3 sm:p-4">
	{#if label}
		<h2 class="mb-1 text-xs font-bold tracking-wider text-muted uppercase">
			{label}
		</h2>
	{/if}
	{#if hint}<p class="mb-3 text-xs text-muted">{hint}</p>{/if}
	{@render children()}
</section>
