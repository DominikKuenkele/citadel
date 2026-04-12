console.debug('[oidc config]', {
    authority: import.meta.env.VITE_OIDC_AUTHORITY,
    client_id: import.meta.env.VITE_OIDC_CLIENT_ID,
    api_url: import.meta.env.VITE_API_URL,
});

export const oidcConfig = {
    authority: import.meta.env.VITE_OIDC_AUTHORITY as string,
    client_id: import.meta.env.VITE_OIDC_CLIENT_ID as string,
    redirect_uri: window.location.origin + '/auth/callback',
    post_logout_redirect_uri: window.location.origin,
    scope: 'openid profile email',
    automaticSilentRenew: true,
    loadUserInfo: true,
};
