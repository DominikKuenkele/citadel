<script lang="ts">
	import { invalidateAll } from '$app/navigation';
	import { resolve } from '$app/paths';
	import { page } from '$app/state';

	const unreachable = $derived(page.error?.unreachable ?? false);
	const retryEvery = 15 * 1000;

	// The page comes back by itself once the server does.
	$effect(() => {
		if (!unreachable) return;
		const timer = setInterval(invalidateAll, retryEvery);
		return () => clearInterval(timer);
	});
</script>

<svelte:window ononline={() => unreachable && invalidateAll()} />

<div class="text-body py-16 text-center">
	{#if unreachable}
		<p class="mb-3">Citadel can't reach the server. Your library is here all the same.</p>
		<a href={resolve('/library')} class="text-link hover:underline">Open the library</a>
	{:else}
		<p>{page.error?.message ?? 'Something went wrong.'}</p>
	{/if}
</div>
