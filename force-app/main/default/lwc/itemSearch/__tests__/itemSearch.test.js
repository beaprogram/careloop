import { createElement } from "lwc";
import ItemSearch, { SEARCH_DELAY_MS } from "c/itemSearch";
import searchItems from "@salesforce/apex/ItemSearchController.searchItems";
import getCategories from "@salesforce/apex/ItemSearchController.getCategories";
import reserveItem from "@salesforce/apex/ItemSearchController.reserveItem";

jest.mock(
  "@salesforce/apex/ItemSearchController.searchItems",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/ItemSearchController.getCategories",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/ItemSearchController.reserveItem",
  () => ({ default: jest.fn() }),
  { virtual: true }
);

const ITEMS = [
  {
    id: "a01000000000001AAA",
    assetTag: "CL-0001",
    modelName: "Northwind Glide 2",
    category: "Rollator",
    serialNumber: "SYN1",
    status: "Available"
  },
  {
    id: "a01000000000002AAA",
    assetTag: "CL-0002",
    modelName: "Tidewater TW-18",
    category: "Wheelchair",
    serialNumber: "SYN2",
    status: "Available"
  }
];
const BORROWER_ID = "003000000000001AAA";

const flushPromises = async () => {
  for (let i = 0; i < 5; i++) {
    // eslint-disable-next-line no-await-in-loop
    await Promise.resolve();
  }
};

const $ = (element, id) =>
  element.shadowRoot.querySelector(`[data-id="${id}"]`);

async function render() {
  const element = createElement("c-item-search", { is: ItemSearch });
  document.body.appendChild(element);
  await flushPromises();
  return element;
}

describe("c-item-search", () => {
  beforeEach(() => {
    getCategories.mockResolvedValue(["Wheelchair", "Rollator"]);
    searchItems.mockResolvedValue(ITEMS);
  });

  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
    jest.useRealTimers();
  });

  it("loads available items and announces the count", async () => {
    const element = await render();
    const rows = element.shadowRoot.querySelectorAll("tbody tr");
    expect(rows).toHaveLength(2);
    expect(rows[0].querySelector("th").textContent).toBe("CL-0001");
    expect($(element, "announcer").textContent).toBe(
      "2 available items found."
    );
    expect(searchItems).toHaveBeenCalledWith({ term: "", category: null });
  });

  it("adds category options after the default", async () => {
    const element = await render();
    const options = $(element, "category").options;
    expect(options.map((o) => o.label)).toEqual([
      "All categories",
      "Wheelchair",
      "Rollator"
    ]);
  });

  it("waits for typing to pause before searching", async () => {
    jest.useFakeTimers();
    const element = await render();
    searchItems.mockClear();
    const input = $(element, "term");
    input.dispatchEvent(new CustomEvent("change", { detail: { value: "CL" } }));
    input.dispatchEvent(
      new CustomEvent("change", { detail: { value: "CL-00" } })
    );
    jest.advanceTimersByTime(SEARCH_DELAY_MS - 1);
    expect(searchItems).not.toHaveBeenCalled();
    jest.advanceTimersByTime(1);
    expect(searchItems).toHaveBeenCalledTimes(1);
    expect(searchItems).toHaveBeenCalledWith({ term: "CL-00", category: null });
  });

  it("searches right away when the category changes", async () => {
    const element = await render();
    searchItems.mockClear();
    $(element, "category").dispatchEvent(
      new CustomEvent("change", { detail: { value: "Wheelchair" } })
    );
    await flushPromises();
    expect(searchItems).toHaveBeenCalledWith({
      term: "",
      category: "Wheelchair"
    });
  });

  it("shows an empty state", async () => {
    searchItems.mockResolvedValue([]);
    const element = await render();
    expect($(element, "results")).toBeNull();
    expect($(element, "empty").textContent).toContain("No available items");
    expect($(element, "announcer").textContent).toBe(
      "0 available items found."
    );
  });

  it("shows a readable error when the search fails", async () => {
    searchItems.mockRejectedValue({
      body: { message: "You do not have access to equipment items." }
    });
    const element = await render();
    expect($(element, "error").textContent).toBe(
      "You do not have access to equipment items."
    );
    expect($(element, "error").getAttribute("role")).toBe("alert");
  });

  it("gives each reserve button a label with the asset tag", async () => {
    const element = await render();
    const buttons = element.shadowRoot.querySelectorAll("tbody button");
    expect(buttons[0].getAttribute("aria-label")).toBe(
      "Reserve CL-0001, Northwind Glide 2"
    );
    expect(buttons[0].tagName).toBe("BUTTON");
  });

  it("opens the reserve panel and moves focus to its heading", async () => {
    const element = await render();
    element.shadowRoot.querySelector("tbody button").click();
    await flushPromises();
    const heading = $(element, "panel-heading");
    expect(heading.textContent).toContain("Reserve CL-0001");
    expect(element.shadowRoot.activeElement).toBe(heading);
    expect($(element, "confirm").disabled).toBe(true);
  });

  it("closes the panel on Escape and returns focus to the row button", async () => {
    const element = await render();
    const rowButton = element.shadowRoot.querySelector("tbody button");
    rowButton.click();
    await flushPromises();
    $(element, "panel").dispatchEvent(
      new KeyboardEvent("keydown", { key: "Escape", bubbles: true })
    );
    await flushPromises();
    expect($(element, "panel")).toBeNull();
    expect(element.shadowRoot.activeElement).toBe(
      element.shadowRoot.querySelector("tbody button")
    );
  });

  it("ignores other keys in the panel", async () => {
    const element = await render();
    element.shadowRoot.querySelector("tbody button").click();
    await flushPromises();
    $(element, "panel").dispatchEvent(
      new KeyboardEvent("keydown", { key: "Enter", bubbles: true })
    );
    await flushPromises();
    expect($(element, "panel")).not.toBeNull();
  });

  it("reserves the item for the chosen borrower and refreshes the list", async () => {
    reserveItem.mockResolvedValue("a02000000000001AAA");
    const element = await render();
    element.shadowRoot.querySelector("tbody button").click();
    await flushPromises();
    $(element, "borrower").dispatchEvent(
      new CustomEvent("change", { detail: { recordId: BORROWER_ID } })
    );
    $(element, "due-date").dispatchEvent(
      new CustomEvent("change", { detail: { value: "2027-01-15" } })
    );
    await flushPromises();
    expect($(element, "confirm").disabled).toBe(false);
    searchItems.mockResolvedValue([ITEMS[1]]);
    $(element, "confirm").click();
    await flushPromises();
    expect(reserveItem).toHaveBeenCalledWith({
      itemId: ITEMS[0].id,
      borrowerId: BORROWER_ID,
      dueDate: "2027-01-15"
    });
    expect($(element, "success").textContent).toBe("CL-0001 is reserved.");
    expect($(element, "panel")).toBeNull();
    expect(element.shadowRoot.querySelectorAll("tbody tr")).toHaveLength(1);
    expect($(element, "announcer").textContent).toBe("CL-0001 is reserved.");
  });

  it("shows the server message when someone else reserved the item first", async () => {
    reserveItem.mockRejectedValue({
      body: {
        message: "Item CL-0001 is no longer available. Its status is Reserved."
      }
    });
    const element = await render();
    element.shadowRoot.querySelector("tbody button").click();
    await flushPromises();
    $(element, "borrower").dispatchEvent(
      new CustomEvent("change", { detail: { recordId: BORROWER_ID } })
    );
    await flushPromises();
    $(element, "confirm").click();
    await flushPromises();
    expect($(element, "error").textContent).toContain("no longer available");
    expect($(element, "panel")).not.toBeNull();
    expect(reserveItem).toHaveBeenCalledWith({
      itemId: ITEMS[0].id,
      borrowerId: BORROWER_ID,
      dueDate: null
    });
  });

  it("does nothing on confirm without a borrower", async () => {
    const element = await render();
    element.shadowRoot.querySelector("tbody button").click();
    await flushPromises();
    $(element, "confirm").click();
    await flushPromises();
    expect(reserveItem).not.toHaveBeenCalled();
  });

  it("passes automated accessibility checks with results and the panel open", async () => {
    const element = await render();
    await expect(element).toBeAccessible();
    element.shadowRoot.querySelector("tbody button").click();
    await flushPromises();
    await expect(element).toBeAccessible();
  });
});
