<script lang="ts">
	import { resolve } from '$app/paths';
	import { page } from '$app/state';
	import { isApp } from '#lib/app.ts';
</script>

<div class="py-16 text-center text-slate-600 dark:text-slate-300">
	{#if isApp}
		<p class="mb-3">Citadel can't reach the server. Your library is here all the same.</p>
		<a href={resolve('/library')} class="text-blue-600 hover:underline dark:text-blue-400"
			>Open the library</a
		>
	{:else}
		<p>{page.error?.message ?? 'Something went wrong.'}</p>
	{/if}
</div>
