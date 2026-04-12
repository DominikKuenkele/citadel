import react from '@vitejs/plugin-react'
import { defineConfig, loadEnv } from 'vite'

export default defineConfig(({ mode }) => {
    const env = loadEnv(mode, '.', '')
    const backendUrl = env.VITE_BACKEND_URL

    return {
        plugins: [react()],
        server: {
            proxy: {
                // All ConnectRPC calls start with the package path /papercrawler.v1.*
                '/papercrawler.v1': {
                    target: backendUrl,
                    changeOrigin: true,
                },
            },
        },
    }
})
