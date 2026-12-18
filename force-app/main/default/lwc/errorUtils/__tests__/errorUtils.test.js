import { reduceErrors } from "c/errorUtils";

describe("reduceErrors", () => {
  it("reads Apex and LDS error shapes", () => {
    expect(reduceErrors({ body: { message: "Apex says no" } })).toEqual([
      "Apex says no"
    ]);
    expect(
      reduceErrors({ body: [{ message: "one" }, { message: "two" }] })
    ).toEqual(["one", "two"]);
    expect(reduceErrors(new Error("plain"))).toEqual(["plain"]);
    expect(reduceErrors({ statusText: "Bad Request" })).toEqual([
      "Bad Request"
    ]);
    expect(reduceErrors({})).toEqual(["Unknown error"]);
  });

  it("accepts arrays and skips empty values", () => {
    expect(reduceErrors([null, { body: { message: "x" } }, undefined])).toEqual(
      ["x"]
    );
  });
});
