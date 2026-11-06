<script lang="ts">
	import AppTokens from '#lib/components/AppTokens.svelte';
	import HarvestedVenues from '#lib/components/HarvestedVenues.svelte';
	import VenueTiers from '#lib/components/VenueTiers.svelte';
	import WeightsForm from '#lib/components/WeightsForm.svelte';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();
</script>

<svelte:head><title>Settings · Citadel</title></svelte:head>

<div class="space-y-4">
	<WeightsForm weights={data.weights} />
	<VenueTiers initial={data.tiers} />
	<HarvestedVenues initial={data.venues} />
	<AppTokens initial={data.tokens} />
</div>
