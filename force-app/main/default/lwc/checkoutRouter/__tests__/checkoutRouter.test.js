import { createElement } from "lwc";
import CheckoutRouter from "c/checkoutRouter";
import getAccess from "@salesforce/apex/CheckoutLwcController.getAccess";
import getLoans from "@salesforce/apex/CheckoutLwcController.getLoans";

jest.mock(
  "@salesforce/apex/CheckoutLwcController.getAccess",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/CheckoutLwcController.getLoans",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/CheckoutLwcController.checkOut",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/CheckoutLwcController.returnLoan",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/CheckoutLwcController.cancelReservation",
  () => ({ default: jest.fn() }),
  {
    virtual: true
  }
);

const flushPromises = async () => {
  for (let i = 0; i < 6; i++) {
    // eslint-disable-next-line no-await-in-loop
    await Promise.resolve();
  }
};
const $ = (element, id) =>
  element.shadowRoot.querySelector(`[data-id="${id}"]`);

async function render() {
  const element = createElement("c-checkout-router", { is: CheckoutRouter });
  document.body.appendChild(element);
  await flushPromises();
  return element;
}

describe("c-checkout-router", () => {
  beforeEach(() => {
    getLoans.mockResolvedValue({ reserved: [], active: [] });
  });

  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("shows the new checkout when the switch permission is on", async () => {
    getAccess.mockResolvedValue({
      useLwc: true,
      legacyUrl: "/apex/LoanCheckout"
    });
    const element = await render();
    expect($(element, "lwc")).not.toBeNull();
    expect($(element, "legacy")).toBeNull();
  });

  it("rollback: shows the Visualforce checkout when the switch permission is off", async () => {
    getAccess.mockResolvedValue({
      useLwc: false,
      legacyUrl: "/apex/LoanCheckout"
    });
    const element = await render();
    expect($(element, "lwc")).toBeNull();
    const frame = $(element, "legacy").querySelector("iframe");
    expect(frame.getAttribute("src")).toBe("/apex/LoanCheckout");
    expect(frame.title).toBe("Classic checkout (Visualforce)");
    expect($(element, "legacy").querySelector("a").rel).toBe(
      "noopener noreferrer"
    );
  });

  it("shows nothing but an error if the switch cannot be read", async () => {
    getAccess.mockRejectedValue({ body: { message: "No access" } });
    const element = await render();
    expect($(element, "error").textContent).toContain("No access");
    expect($(element, "lwc")).toBeNull();
    expect($(element, "legacy")).toBeNull();
  });

  it("passes automated accessibility checks in both modes", async () => {
    getAccess.mockResolvedValue({
      useLwc: false,
      legacyUrl: "/apex/LoanCheckout"
    });
    const legacy = await render();
    await expect(legacy).toBeAccessible();
    document.body.removeChild(legacy);
    getAccess.mockResolvedValue({
      useLwc: true,
      legacyUrl: "/apex/LoanCheckout"
    });
    const modern = await render();
    await expect(modern).toBeAccessible();
  });
});
