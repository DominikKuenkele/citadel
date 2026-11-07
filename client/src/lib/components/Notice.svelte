<script lang="ts">
	let { message }: { message: string | undefined } = $props();
</script>

{#if message}
	<p
		role="status"
		class="mb-3 rounded-md border border-amber-300 bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-200"
	>
		{message}
	</p>
{/if}
