<script lang="ts">
	import type { Snippet } from 'svelte';
	import Popover from '#lib/components/Popover.svelte';
	import { dismissible } from '#lib/ui/dismissible.ts';

	let {
		title,
		place,
		open = $bindable(false),
		class: classes = 'relative',
		trigger,
		children
	}: {
		title: string;
		// See Popover.
		place: string;
		open?: boolean;
		class?: string;
		trigger: Snippet;
		children: Snippet;
	} = $props();
</script>

<div class={classes} {@attach dismissible(() => (open = false))}>
	{@render trigger()}
	{#if open}
		<Popover {title} {place} onclose={() => (open = false)}>
			{@render children()}
		</Popover>
	{/if}
</div>
