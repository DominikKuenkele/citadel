<script lang="ts">
	import { resolve } from '$app/paths';
	import { page } from '$app/state';
</script>

<div class="py-16 text-center text-slate-600 dark:text-slate-300">
	{#if page.error?.unreachable}
		<p class="mb-3">Citadel can't reach the server. Your library is here all the same.</p>
		<a href={resolve('/library')} class="text-blue-600 dark:text-blue-400 hover:underline"
			>Open the library</a
		>
	{:else}
		<p>{page.error?.message ?? 'Something went wrong.'}</p>
	{/if}
</div>
