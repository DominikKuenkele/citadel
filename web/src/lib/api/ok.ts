// The answer's data if it succeeded; anything else is a bug or an outage, not an outcome.
export function ok<R extends { status: number; data: unknown }>(
	response: R
): Extract<R, { status: 200 }>['data'] {
	if (response.status !== 200) {
		alert('Citadel could not do that; try again.');
		throw new Error(`Request failed with ${response.status}`);
	}
	return response.data as Extract<R, { status: 200 }>['data'];
}
