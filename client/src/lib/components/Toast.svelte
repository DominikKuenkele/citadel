<script lang="ts">
	import { toast } from '#lib/ui/toast.svelte.ts';
</script>

{#if toast.message}
	<p
		role="alert"
		class="fixed inset-x-3 bottom-20 z-50 mx-auto max-w-md rounded-md bg-slate-900 px-4 py-2.5 text-center text-sm text-white shadow-lg md:bottom-6 dark:bg-slate-100 dark:text-slate-900"
	>
		{toast.message}
	</p>
{/if}
