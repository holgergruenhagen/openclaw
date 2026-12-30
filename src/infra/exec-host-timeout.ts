export const EXEC_HOST_RESPONSE_GRACE_MS = 20_000;

// Mac apps and Gateways update separately, so both policy helpers of one command
// wait inside the window above, next to the 15 s prompt, instead of extending it.
export const NATIVE_EXEC_OWNER_WAIT_MS = 1_000;
