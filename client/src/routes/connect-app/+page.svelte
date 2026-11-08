<script lang="ts">
	import { page } from '$app/state';
	import { postApiLogins } from '#lib/api/generated/client.ts';
	import { ok } from '#lib/api/ok.ts';
	import Notice from '#lib/components/Notice.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Section from '#lib/components/Section.svelte';
	import { inputClass, primaryButtonClass } from '#lib/ui/styles.ts';

	const param = (name: string) => page.url.searchParams.get(name) ?? '';

	let device = $state(param('device'));
	let problem: string | undefined = $state();
	let granted = $state(false);

	// Takes a click, so that merely opening a link can't sign anything in.
	async function grant(event: SubmitEvent) {
		event.preventDefault();
		const outcome = ok(
			await postApiLogins({ device, challenge: param('challenge'), returnTo: param('returnTo') })
		);
		if (outcome.outcome === 'refused') {
			problem = outcome.reason;
			return;
		}
		granted = true;
		location.assign(outcome.redirect);
	}
</script>

<PageHeader
	title="Sign in the app"
	description="Let the Citadel app on this device use your account."
/>

<div class="mt-4">
	<Section>
		<Notice message={problem} />
		{#if granted}
			<p class="text-sm">Signed in. You can close this tab and return to the app.</p>
		{:else}
			<p class="mb-3 text-sm text-body">
				Only go on if you just started signing in from a Citadel app on this device. Someone who
				sent you this link could otherwise get into your account.
			</p>
			<form onsubmit={grant} class="flex flex-col gap-3">
				<input
					required
					bind:value={device}
					aria-label="Device name"
					placeholder="Device, e.g. Phone"
					class={inputClass}
				/>
				<button type="submit" class="{primaryButtonClass} self-end">Sign in the app</button>
			</form>
		{/if}
	</Section>
</div>
