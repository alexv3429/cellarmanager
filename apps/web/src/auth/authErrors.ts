export function getAuthErrorMessage(error: unknown): string {
  // An upstream proxy may return plain text or HTML instead of the JSON
  // expected by the authentication client. Avoid displaying parser internals.
  if (
    error instanceof SyntaxError ||
    (error instanceof Error &&
      "originalError" in error &&
      error.originalError instanceof SyntaxError)
  ) {
    return "The authentication service returned an unexpected response. Reload the page and try again."
  }

  return error instanceof Error
    ? error.message
    : "Unable to complete authentication"
}
