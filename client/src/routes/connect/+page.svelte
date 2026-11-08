<script lang="ts">
	import { getApiMe } from '#lib/api/generated/client.ts';
	import { ok } from '#lib/api/ok.ts';
	import { signInThroughBrowser } from '#lib/app.ts';
	import { library } from '#lib/library/library.ts';
	import Notice from '#lib/components/Notice.svelte';
	import PageHeader from '#lib/components/PageHeader.svelte';
	import Section from '#lib/components/Section.svelte';
	import { primaryButtonClass } from '#lib/ui/styles.ts';

	let problem: string | undefined = $state();
	let waiting = $state(false);

	async function connect() {
		problem = undefined;
		try {
			// Any answer will do: it only shows the server is there.
			await fetch('/api/me');
		} catch {
			problem = 'Citadel could not be reached.';
			return;
		}
		waiting = true;
		problem = await signInThroughBrowser();
		waiting = false;
		if (problem) return;
		await library.signedInAs(ok(await getApiMe()).name);
		// Loads the app anew, signed in.
		location.assign('/');
	}
</script>

<PageHeader title="Connect" description="Connect this app to your Citadel." />

<div class="mt-4">
	<Section>
		<Notice message={problem} />
		<button type="button" class={primaryButtonClass} onclick={connect}>
			{waiting ? 'Waiting for your browser…' : 'Sign in with your browser'}
		</button>
	</Section>
</div>
