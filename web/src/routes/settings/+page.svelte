<script lang="ts">
	import AppTokens from '#lib/components/AppTokens.svelte';
	import HarvestedVenues from '#lib/components/HarvestedVenues.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import VenueTiers from '#lib/components/VenueTiers.svelte';
	import WeightsForm from '#lib/components/WeightsForm.svelte';
	import type { PageProps } from './$types';

	let { data }: PageProps = $props();
</script>

<PageHeader
	title="Settings"
	description="How the total score of a paper is put together, how venues are rated, and which venues are imported."
/>

<div class="mt-4 space-y-4">
	<WeightsForm weights={data.weights} />
	<VenueTiers initial={data.tiers} />
	<HarvestedVenues initial={data.venues} />
	<AppTokens initial={data.tokens} />
</div>
