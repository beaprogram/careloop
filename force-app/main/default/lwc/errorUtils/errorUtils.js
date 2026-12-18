/**
 * Turns Apex, LDS and JavaScript errors into readable strings.
 * @param {*} errors one error or an array of errors
 * @returns {string[]} messages
 */
export function reduceErrors(errors) {
  const list = Array.isArray(errors) ? errors : [errors];
  return list
    .filter((error) => !!error)
    .map((error) => {
      if (Array.isArray(error.body)) {
        return error.body.map((e) => e.message);
      }
      if (error.body && typeof error.body.message === "string") {
        return error.body.message;
      }
      if (typeof error.message === "string") {
        return error.message;
      }
      return error.statusText || "Unknown error";
    })
    .flat()
    .filter((message) => !!message);
}
