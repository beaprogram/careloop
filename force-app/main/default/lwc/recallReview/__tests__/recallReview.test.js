import { createElement } from "lwc";
import RecallReview from "c/recallReview";
import getPendingMatches from "@salesforce/apex/RecallReviewController.getPendingMatches";
import confirmMatch from "@salesforce/apex/RecallReviewController.confirmMatch";
import rejectMatch from "@salesforce/apex/RecallReviewController.rejectMatch";
import checkSerialNumbers from "@salesforce/apex/RecallReviewController.checkSerialNumbers";

jest.mock(
  "@salesforce/apex/RecallReviewController.getPendingMatches",
  () => ({ default: jest.fn() }),
  {
    virtual: true
  }
);
jest.mock(
  "@salesforce/apex/RecallReviewController.confirmMatch",
  () => ({ default: jest.fn() }),
  {
    virtual: true
  }
);
jest.mock(
  "@salesforce/apex/RecallReviewController.rejectMatch",
  () => ({ default: jest.fn() }),
  {
    virtual: true
  }
);

jest.mock(
  "@salesforce/apex/RecallReviewController.checkSerialNumbers",
  () => ({ default: jest.fn() }),
  {
    virtual: true
  }
);

const OFFICIAL =
  "https://recalls-rappels.canada.ca/en/alert-recall/medline-bariatric-rollator";
const MATCHES = [
  {
    id: "a05000000000001AAA",
    name: "RM-00001",
    score: 100,
    reason:
      'Manufacturer word "medline" appears in the notice (+40).\n2 of 2 model name words match (bariatric, rollator) (+40).\nA Rollator word appears in the notice (+20).\nText match only. Confirm the model, serial or lot against the official notice before acting.',
    nid: "82734",
    title: "Medline Bariatric Rollator",
    issue: "Performance",
    recallClass: "Type II",
    officialUrl: OFFICIAL,
    modelName: "Medline Bariatric Rollator",
    manufacturer: "Medline",
    itemsAffected: 4
  },
  {
    id: "a05000000000002AAA",
    name: "RM-00002",
    score: 40,
    reason: "Manufacturer does not appear.\nText match only.",
    nid: "1",
    title: "Rollator walker",
    officialUrl: null,
    modelName: "Northwind Glide 2",
    manufacturer: "Northwind",
    itemsAffected: 1
  }
];

const flushPromises = async () => {
  for (let i = 0; i < 6; i++) {
    // eslint-disable-next-line no-await-in-loop
    await Promise.resolve();
  }
};

const $ = (element, id) =>
  element.shadowRoot.querySelector(`[data-id="${id}"]`);

async function render() {
  const element = createElement("c-recall-review", { is: RecallReview });
  document.body.appendChild(element);
  await flushPromises();
  return element;
}

async function openFirst(element, index = 0) {
  element.shadowRoot.querySelectorAll("button[data-match-id]")[index].click();
  await flushPromises();
}

async function fill(element, notes, checked) {
  $(element, "notes").dispatchEvent(
    new CustomEvent("change", { detail: { value: notes } })
  );
  if (checked !== undefined) {
    $(element, "checked").dispatchEvent(
      new CustomEvent("change", { detail: { checked } })
    );
  }
  await flushPromises();
}

describe("c-recall-review", () => {
  beforeEach(() => {
    getPendingMatches.mockResolvedValue(MATCHES);
  });

  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("lists pending matches and announces the count", async () => {
    const element = await render();
    const rows = element.shadowRoot.querySelectorAll("tbody tr");
    expect(rows).toHaveLength(2);
    expect(rows[0].textContent).toContain("4 items");
    expect(rows[1].textContent).toContain("1 item");
    expect($(element, "announcer").textContent).toBe(
      "2 matches waiting for review."
    );
    expect($(element, "disclaimer").textContent).toContain("not safety advice");
  });

  it("shows an empty state", async () => {
    getPendingMatches.mockResolvedValue([]);
    const element = await render();
    expect($(element, "empty")).not.toBeNull();
    expect($(element, "announcer").textContent).toBe(
      "0 matches waiting for review."
    );
  });

  it("shows a readable error when loading fails", async () => {
    getPendingMatches.mockRejectedValue({
      body: {
        message: "Ask an admin for the CareLoop Safety Reviewer permission set."
      }
    });
    const element = await render();
    expect($(element, "error").textContent).toContain("Safety Reviewer");
  });

  it("opens the panel with reasons and a safe official link, and moves focus", async () => {
    const element = await render();
    await openFirst(element);
    expect(element.shadowRoot.activeElement).toBe($(element, "panel-heading"));
    expect($(element, "reasons").querySelectorAll("li")).toHaveLength(4);
    const link = $(element, "official-link");
    expect(link.href).toBe(OFFICIAL);
    expect(link.target).toBe("_blank");
    expect(link.rel).toBe("noopener noreferrer");
  });

  it("keeps confirm disabled until notes and the official notice tick are both given", async () => {
    const element = await render();
    await openFirst(element);
    expect($(element, "confirm").disabled).toBe(true);
    expect($(element, "reject").disabled).toBe(true);
    await fill(element, "Compared the model name.");
    expect($(element, "confirm").disabled).toBe(true);
    expect($(element, "reject").disabled).toBe(false);
    await fill(element, "   ", true);
    expect($(element, "confirm").disabled).toBe(true);
    await fill(element, "Compared the model name.", true);
    expect($(element, "confirm").disabled).toBe(false);
  });

  it("cannot confirm a notice that has no official link", async () => {
    const element = await render();
    await openFirst(element, 1);
    expect($(element, "official-link")).toBeNull();
    expect($(element, "no-link")).not.toBeNull();
    await fill(element, "Looked it up.", true);
    expect($(element, "confirm").disabled).toBe(true);
    $(element, "confirm").click();
    await flushPromises();
    expect(confirmMatch).not.toHaveBeenCalled();
  });

  it("confirms, reports the outcome and reloads", async () => {
    confirmMatch.mockResolvedValue({
      itemsHeld: 4,
      reservationsCancelled: 1,
      tasksCreated: 2
    });
    const element = await render();
    getPendingMatches.mockResolvedValue([MATCHES[1]]);
    await openFirst(element);
    await fill(element, "Compared the model name.", true);
    $(element, "confirm").click();
    await flushPromises();
    expect(confirmMatch).toHaveBeenCalledWith({
      matchId: MATCHES[0].id,
      notes: "Compared the model name.",
      checkedOfficialNotice: true
    });
    const message =
      "Confirmed RM-00001. 4 on safety hold, 1 reservations cancelled, 2 follow-up tasks created.";
    expect($(element, "success").textContent).toContain(message);
    expect($(element, "announcer").textContent).toBe(message);
    expect($(element, "panel")).toBeNull();
    expect(element.shadowRoot.querySelectorAll("tbody tr")).toHaveLength(1);
  });

  it("rejects with notes and says nothing changed", async () => {
    rejectMatch.mockResolvedValue();
    const element = await render();
    await openFirst(element, 1);
    await fill(element, "Different brand.");
    $(element, "reject").click();
    await flushPromises();
    expect(rejectMatch).toHaveBeenCalledWith({
      matchId: MATCHES[1].id,
      notes: "Different brand."
    });
    expect($(element, "success").textContent).toContain(
      "Rejected RM-00002. No items changed."
    );
  });

  it("does not call the server when reject is clicked without notes", async () => {
    const element = await render();
    await openFirst(element);
    $(element, "reject").click();
    await flushPromises();
    expect(rejectMatch).not.toHaveBeenCalled();
  });

  it("shows the server message when another reviewer decided first", async () => {
    rejectMatch.mockRejectedValue({
      body: {
        message: "This match was already reviewed. Its status is Confirmed."
      }
    });
    const element = await render();
    await openFirst(element);
    await fill(element, "Not a match.");
    $(element, "reject").click();
    await flushPromises();
    expect($(element, "error").textContent).toContain("already reviewed");
    expect($(element, "panel")).not.toBeNull();
  });

  it("closes on Escape and returns focus to the row button, ignoring other keys", async () => {
    const element = await render();
    await openFirst(element);
    $(element, "panel").dispatchEvent(
      new KeyboardEvent("keydown", { key: "Enter" })
    );
    await flushPromises();
    expect($(element, "panel")).not.toBeNull();
    $(element, "panel").dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape" })
    );
    await flushPromises();
    expect($(element, "panel")).toBeNull();
    expect(element.shadowRoot.activeElement).toBe(
      element.shadowRoot.querySelector(
        `button[data-match-id="${MATCHES[0].id}"]`
      )
    );
  });

  it("closes with the Close button", async () => {
    const element = await render();
    await openFirst(element);
    $(element, "close").click();
    await flushPromises();
    expect($(element, "panel")).toBeNull();
  });

  it("passes automated accessibility checks with the list and the panel open", async () => {
    const element = await render();
    await expect(element).toBeAccessible();
    await openFirst(element);
    await expect(element).toBeAccessible();
  });

  it("checks serial numbers from the notice against the fleet", async () => {
    checkSerialNumbers.mockResolvedValue([
      {
        serial: "SYN-AAAAA-000001",
        found: true,
        assetTag: "HX-000001",
        modelName: "Medline Bariatric Rollator",
        status: "Retired"
      },
      { serial: "NOPE", found: false }
    ]);
    const element = await render();
    await openFirst(element);
    expect($(element, "check-serials").disabled).toBe(true);
    $(element, "serials").dispatchEvent(
      new CustomEvent("change", { detail: { value: "SYN-AAAAA-000001, NOPE" } })
    );
    await flushPromises();
    $(element, "check-serials").click();
    await flushPromises();
    expect(checkSerialNumbers).toHaveBeenCalledWith({
      serialText: "SYN-AAAAA-000001, NOPE"
    });
    const items = $(element, "serial-hits").querySelectorAll("li");
    expect(items[0].textContent).toBe(
      "SYN-AAAAA-000001: HX-000001, Medline Bariatric Rollator, Retired"
    );
    expect(items[1].textContent).toBe("NOPE: not in our fleet");
    expect($(element, "serial-summary").textContent).toBe(
      "1 of 2 serial number results are items in our fleet."
    );
    expect($(element, "announcer").textContent).toBe(
      "1 of 2 serial number results are items in our fleet."
    );
  });

  it("shows the server message when the serial check is refused", async () => {
    checkSerialNumbers.mockRejectedValue({
      body: { message: "Check at most 50 serial numbers at a time." }
    });
    const element = await render();
    await openFirst(element);
    $(element, "serials").dispatchEvent(
      new CustomEvent("change", { detail: { value: "A B C" } })
    );
    await flushPromises();
    $(element, "check-serials").click();
    await flushPromises();
    expect($(element, "error").textContent).toContain("at most 50");
    expect($(element, "serial-hits")).toBeNull();
  });

  it("ignores the serial check button while it is disabled", async () => {
    const element = await render();
    await openFirst(element);
    $(element, "check-serials").click();
    await flushPromises();
    expect(checkSerialNumbers).not.toHaveBeenCalled();
  });
});
