export const APP_VERSION = "0.6.0";

declare const __APP_BUILD_COMMIT__: string | null
export const APP_BUILD_COMMIT = typeof __APP_BUILD_COMMIT__ === "string" ? __APP_BUILD_COMMIT__ : null
