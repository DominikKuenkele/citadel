<script lang="ts">
	import { syncState } from '#lib/library/local/sync.svelte.ts';

	const waiting = $derived(
		syncState.waiting === 1 ? '1 change to send' : `${syncState.waiting} changes to send`
	);
</script>

{#if syncState.trouble}
	<p class="mb-2 text-center text-xs text-slate-500 dark:text-slate-400">
		{syncState.trouble === 'offline' ? 'Offline' : "Can't sync right now"}{syncState.waiting > 0
			? ` · ${waiting}`
			: ''}
	</p>
{/if}
{#each syncState.refused as reason, index (index)}
	<div
		class="mb-2 flex items-center gap-2 rounded-md border border-amber-300 bg-amber-50 px-3 py-1 text-sm text-amber-800 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-200"
	>
		<span class="flex-1">Not synced: {reason}</span>
		<button
			type="button"
			aria-label="Dismiss"
			onclick={() => syncState.refused.splice(index, 1)}
			class="h-8 w-8 shrink-0 max-md:h-11 max-md:w-11">×</button
		>
	</div>
{/each}
