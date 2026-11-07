<script lang="ts">
	let { title, description }: { title: string; description: string } = $props();
</script>

<svelte:head><title>{title} · Citadel</title></svelte:head>

<div>
	<h1 class="text-2xl font-semibold">{title}</h1>
	<p class="mt-1 text-sm text-slate-500 dark:text-slate-400">{description}</p>
</div>
