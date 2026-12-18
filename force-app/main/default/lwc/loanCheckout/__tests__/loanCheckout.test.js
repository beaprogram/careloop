import { createElement } from "lwc";
import LoanCheckout, { SEARCH_DELAY_MS } from "c/loanCheckout";
import getLoans from "@salesforce/apex/CheckoutLwcController.getLoans";
import checkOut from "@salesforce/apex/CheckoutLwcController.checkOut";
import returnLoan from "@salesforce/apex/CheckoutLwcController.returnLoan";
import cancelReservation from "@salesforce/apex/CheckoutLwcController.cancelReservation";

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

const RESERVED = {
  id: "a02000000000001AAA",
  name: "LN-000001",
  assetTag: "CL-0001",
  modelName: "Northwind Glide 2",
  borrowerName: "Synthetic Borrower <b>1</b>",
  dueDate: "2027-01-10",
  isOverdue: false,
  agreementUrl: "/apex/LoanAgreementPdf?id=a02000000000001AAA"
};
const ACTIVE = {
  id: "a02000000000002AAA",
  name: "LN-000002",
  assetTag: "CL-0002",
  modelName: "Tidewater TW-18",
  borrowerName: "Synthetic Borrower 2",
  dueDate: "2026-12-01",
  isOverdue: true,
  agreementUrl: "/apex/LoanAgreementPdf?id=a02000000000002AAA"
};

const flushPromises = async () => {
  for (let i = 0; i < 8; i++) {
    // eslint-disable-next-line no-await-in-loop
    await Promise.resolve();
  }
};
const $ = (element, id) =>
  element.shadowRoot.querySelector(`[data-id="${id}"]`);
const button = (element, action) =>
  element.shadowRoot.querySelector(`button[data-action="${action}"]`);

async function render() {
  const element = createElement("c-loan-checkout", { is: LoanCheckout });
  document.body.appendChild(element);
  await flushPromises();
  return element;
}

describe("c-loan-checkout", () => {
  beforeEach(() => {
    getLoans.mockResolvedValue({ reserved: [RESERVED], active: [ACTIVE] });
  });

  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
    jest.useRealTimers();
  });

  it("parity 1 and 2: lists reserved and on-loan loans with an overdue marker", async () => {
    const element = await render();
    const reservedRow = $(element, "reserved").querySelector("tbody tr");
    expect(reservedRow.textContent).toContain("LN-000001");
    expect(reservedRow.textContent).toContain("CL-0001");
    expect(reservedRow.textContent).toContain("Northwind Glide 2");
    expect($(element, "active").querySelectorAll("tbody tr")).toHaveLength(1);
    expect($(element, "overdue").textContent).toBe("Overdue");
    expect($(element, "announcer").textContent).toBe(
      "1 reserved and 1 on loan."
    );
  });

  it("parity 3: searches by asset tag or borrower after typing pauses", async () => {
    jest.useFakeTimers();
    const element = await render();
    getLoans.mockClear();
    $(element, "term").dispatchEvent(
      new CustomEvent("change", { detail: { value: "CL-0" } })
    );
    $(element, "term").dispatchEvent(
      new CustomEvent("change", { detail: { value: "CL-00" } })
    );
    jest.advanceTimersByTime(SEARCH_DELAY_MS);
    expect(getLoans).toHaveBeenCalledTimes(1);
    expect(getLoans).toHaveBeenCalledWith({ term: "CL-00" });
  });

  it("parity 4 and 7: checks out a reserved loan and shows the message", async () => {
    checkOut.mockResolvedValue({
      success: true,
      message: "LN-000001 is checked out."
    });
    const element = await render();
    getLoans.mockResolvedValue({
      reserved: [],
      active: [ACTIVE, { ...RESERVED, isOverdue: false }]
    });
    button(element, "checkout").click();
    await flushPromises();
    expect(checkOut).toHaveBeenCalledWith({ loanId: RESERVED.id });
    expect($(element, "success").textContent).toContain(
      "LN-000001 is checked out."
    );
    expect($(element, "announcer").textContent).toBe(
      "LN-000001 is checked out."
    );
    expect($(element, "reserved-empty")).not.toBeNull();
  });

  it("parity 5: cancels a reservation", async () => {
    cancelReservation.mockResolvedValue({
      success: true,
      message: "Reservation LN-000001 cancelled."
    });
    const element = await render();
    button(element, "cancel").click();
    await flushPromises();
    expect(cancelReservation).toHaveBeenCalledWith({ loanId: RESERVED.id });
    expect($(element, "success").textContent).toContain("cancelled");
  });

  it("parity 6: returns a loan", async () => {
    returnLoan.mockResolvedValue({
      success: true,
      message: "LN-000002 is returned."
    });
    const element = await render();
    button(element, "return").click();
    await flushPromises();
    expect(returnLoan).toHaveBeenCalledWith({ loanId: ACTIVE.id });
    expect($(element, "success").textContent).toContain("returned");
  });

  it("parity 8: a stale row shows the service message, not a crash", async () => {
    checkOut.mockResolvedValue({
      success: false,
      errorCode: "WRONG_STATUS",
      message: "LN-000001 is On Loan now, so it cannot be checked out."
    });
    const element = await render();
    button(element, "checkout").click();
    await flushPromises();
    expect($(element, "error").textContent).toContain("cannot be checked out");
    expect($(element, "announcer").textContent).toContain(
      "cannot be checked out"
    );
  });

  it("parity 9: a user without access sees a clear message", async () => {
    getLoans.mockRejectedValue({
      body: {
        message:
          "You do not have access to loans. Ask an admin for the CareLoop Staff permission set."
      }
    });
    const element = await render();
    expect($(element, "error").textContent).toContain("CareLoop Staff");
    expect($(element, "reserved-empty")).not.toBeNull();
  });

  it("parity 10: borrower text is shown as text, never as HTML", async () => {
    const element = await render();
    const cell = $(element, "reserved").querySelector(
      "tbody tr td:nth-of-type(3)"
    );
    expect(cell.textContent).toBe("Synthetic Borrower <b>1</b>");
    expect(cell.querySelector("b")).toBeNull();
  });

  it("parity 12: links each loan to its agreement PDF in a new tab", async () => {
    const element = await render();
    const link = $(element, "reserved").querySelector("a");
    expect(link.getAttribute("href")).toBe(RESERVED.agreementUrl);
    expect(link.target).toBe("_blank");
    expect(link.rel).toBe("noopener noreferrer");
  });

  it("disables the row buttons while an action is running and ignores a second click", async () => {
    let finish;
    checkOut.mockReturnValue(new Promise((resolve) => (finish = resolve)));
    const element = await render();
    button(element, "checkout").click();
    await flushPromises();
    expect(button(element, "checkout").disabled).toBe(true);
    button(element, "cancel").click();
    expect(cancelReservation).not.toHaveBeenCalled();
    finish({ success: true, message: "done" });
    await flushPromises();
    expect(button(element, "checkout").disabled).toBe(false);
  });

  it("shows a thrown server error", async () => {
    returnLoan.mockRejectedValue({ body: { message: "Server unavailable" } });
    const element = await render();
    button(element, "return").click();
    await flushPromises();
    expect($(element, "error").textContent).toContain("Server unavailable");
  });

  it("passes automated accessibility checks", async () => {
    const element = await render();
    await expect(element).toBeAccessible();
  });
});
