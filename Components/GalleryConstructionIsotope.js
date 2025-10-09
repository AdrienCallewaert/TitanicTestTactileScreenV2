document.addEventListener("DOMContentLoaded", async () => {
  const grid = document.querySelector("#gallery");
  if (!grid) return;

  if (!grid.querySelector(".grid-sizer")) {
    const sizer = document.createElement("div");
    sizer.classList.add("grid-sizer");
    grid.prepend(sizer);
  }

  const normalizeKey = (value = "") =>
    value
      .toString()
      .replace(/[^a-z0-9]+/gi, "")
      .toLowerCase();

  const DATA_SOURCES = {
    images: "Assets/Data/GalleryImagesConstruction.json",
    labels: "Assets/Data/GalleryImagesConstructionLang.json",
    ui: "Assets/Data/Gallery.json"
  };

  let imagesData;
  let translationsData;
  try {
    const [resImages, resTranslations] = await Promise.all([
      fetch(DATA_SOURCES.images, { cache: "no-store" }),
      fetch(DATA_SOURCES.labels, { cache: "no-store" })
    ]);

    imagesData = await resImages.json();
    translationsData = await resTranslations.json();
  } catch (error) {
    console.error("❌ Erreur de chargement des données de galerie :", error);
    return;
  }

  const categoryDictionary = Object.entries(translationsData || {}).reduce(
    (acc, [rawKey, value]) => {
      const key = normalizeKey(rawKey);
      if (key && !acc[key]) acc[key] = value;
      return acc;
    },
    {}
  );

  const getSavedLang = () =>
    localStorage.getItem("lang") || (navigator.language || "en").slice(0, 2);

  const getCategoryLabel = (category, lang = getSavedLang()) => {
    const normalized = normalizeKey(category);
    const entry =
      categoryDictionary[normalized] ||
      translationsData?.[category] ||
      translationsData?.[category?.toLowerCase?.()];

    const text = entry?.text || {};
    return (
      text[lang] ||
      text[lang?.toLowerCase?.()] ||
      text.en ||
      category
    );
  };

  const items = [];
  Object.entries(imagesData || {}).forEach(([category, images = []]) => {
    const categoryClass = normalizeKey(category) || category.toLowerCase();
    images.forEach((src) => {
      const wrapper = document.createElement("div");
      wrapper.classList.add("grid-item", "loading");
      if (categoryClass) wrapper.classList.add(categoryClass);
      wrapper.dataset.category = category;

      const img = document.createElement("img");
      img.dataset.src = src;
      img.alt = getCategoryLabel(category);
      img.decoding = "async";
      img.loading = "lazy";

      wrapper.appendChild(img);
      items.push(wrapper);
    });
  });

  if (items.length) {
    const fragment = document.createDocumentFragment();
    items.forEach((item) => fragment.appendChild(item));
    grid.appendChild(fragment);
  }

  const iso = new Isotope(grid, {
    itemSelector: ".grid-item",
    percentPosition: true,
    masonry: { columnWidth: ".grid-sizer", gutter: 10 },
    transitionDuration: "0.35s"
  });

  let currentFilter = "*";
  let layoutScheduled = false;
  const scheduleLayout = () => {
    if (!iso) return;
    if (layoutScheduled) return;
    layoutScheduled = true;
    requestAnimationFrame(() => {
      iso.arrange({ filter: currentFilter });
      iso.layout();
      layoutScheduled = false;
    });
  };

  const MAX_CONCURRENT = 6;
  const INITIAL_BATCH = 18;
  const loadQueue = [];
  let activeLoads = 0;

  const markVisible = (item) => {
    if (!item) return;
    item.classList.remove("loading");
    item.classList.add("visible");
  };

  const processQueue = () => {
    while (activeLoads < MAX_CONCURRENT && loadQueue.length) {
      const img = loadQueue.shift();
      if (!img || img.dataset.loaded === "true" || img.dataset.loading === "true") {
        continue;
      }

      const item = img.closest(".grid-item");
      img.dataset.loading = "true";
      activeLoads += 1;

      const finalize = () => {
        img.dataset.loaded = "true";
        img.dataset.loading = "false";
        activeLoads = Math.max(0, activeLoads - 1);
        markVisible(item);
        scheduleLayout();
        processQueue();
      };

      img.addEventListener("load", finalize, { once: true });
      img.addEventListener(
        "error",
        () => {
          item?.classList.add("error");
          finalize();
        },
        { once: true }
      );

      img.src = img.dataset.src;
    }
  };

  const enqueueImage = (img) => {
    if (!img || img.dataset.loaded === "true") return;
    loadQueue.push(img);
    processQueue();
  };

  let lazyObserver = null;
  if ("IntersectionObserver" in window) {
    lazyObserver = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (!entry.isIntersecting) return;
        lazyObserver.unobserve(entry.target);
        const img = entry.target.querySelector("img");
        enqueueImage(img);
      });
    }, {
      rootMargin: "300px 0px"
    });
  }

  items.forEach((item, index) => {
    const img = item.querySelector("img");
    if (!img) return;
    if (index < INITIAL_BATCH || !lazyObserver) {
      enqueueImage(img);
    } else {
      lazyObserver.observe(item);
    }
  });

  const buttons = document.querySelectorAll(".filter-button");
  const clearFilterState = () => buttons.forEach((btn) => btn.classList.remove("active"));

  const applyFilter = (filterValue) => {
    currentFilter = filterValue || "*";
    grid.classList.add("no-animation");
    if (typeof iso.once === "function") {
      iso.once("arrangeComplete", () => grid.classList.remove("no-animation"));
    } else {
      setTimeout(() => grid.classList.remove("no-animation"), 320);
    }
    iso.arrange({ filter: currentFilter });
    window.scrollTo({ top: 0, behavior: "smooth" });
  };

  buttons.forEach((button) => {
    button.addEventListener("click", () => {
      clearFilterState();
      button.classList.add("active");
      applyFilter(button.getAttribute("data-filter"));
    });
  });

  const lightbox = document.getElementById("lightbox");
  const lightboxImg = document.getElementById("lightbox-img");
  const closeBtn = lightbox?.querySelector(".close");

  grid.addEventListener("click", (event) => {
    const target = event.target.closest("img");
    if (!target || !lightbox || !lightboxImg) return;
    lightboxImg.src = target.src;
    lightbox.classList.add("show");
    document.body.style.overflow = "hidden";
  });

  const closeLightbox = () => {
    if (!lightbox) return;
    lightbox.classList.remove("show");
    document.body.style.overflow = "";
  };

  closeBtn?.addEventListener("click", closeLightbox);
  lightbox?.addEventListener("click", (event) => {
    if (event.target === lightbox) closeLightbox();
  });

  let uiTranslationsCache = null;
  const getUiTranslations = async () => {
    if (uiTranslationsCache) return uiTranslationsCache;
    const res = await fetch(DATA_SOURCES.ui, { cache: "no-store" });
    uiTranslationsCache = await res.json();
    return uiTranslationsCache;
  };

  const updateFilterLabels = (lang, data) => {
    document.querySelectorAll(".filter-button").forEach((btn) => {
      const filterValue = btn.getAttribute("data-filter") || "";
      if (filterValue === "*") {
        const allText =
          data.titleall?.text?.[lang] ||
          data.titleAll?.text?.[lang] ||
          data.titleall?.text?.en ||
          "All";
        btn.textContent = allText;
        return;
      }

      const normalized = normalizeKey(filterValue.replace(".", ""));
      const possibleKeys = [
        `title${normalized.charAt(0).toUpperCase() + normalized.slice(1)}`,
        normalized,
        normalized.toLowerCase()
      ];

      let text;
      for (const key of possibleKeys) {
        text =
          data[key]?.text?.[lang] ||
          data[key]?.text?.en ||
          categoryDictionary[key]?.text?.[lang] ||
          categoryDictionary[key]?.text?.en;
        if (text) break;
      }

      btn.textContent = text || btn.textContent;
    });
  };

  const updateImageAlts = (lang) => {
    grid.querySelectorAll(".grid-item").forEach((item) => {
      const category = item.dataset.category;
      const img = item.querySelector("img");
      if (!img || !category) return;
      img.alt = getCategoryLabel(category, lang);
    });
  };

  const loadLanguage = async (lang = getSavedLang()) => {
    try {
      const data = await getUiTranslations();

      document.querySelectorAll("[data-i18n]").forEach((element) => {
        const key = element.dataset.i18n;
        const normalizedKey = key in data ? key : key?.toLowerCase?.();
        const translation = data[normalizedKey]?.text?.[lang];
        if (translation) {
          element.textContent = translation;
        }
      });

      updateFilterLabels(lang, data);
      updateImageAlts(lang);

      const selected = document.querySelector(".selected-option");
      const options = document.querySelectorAll("#select-options li");
      options.forEach((option) => option.classList.remove("selected"));
      const active = document.querySelector(`#select-options li[data-value="${lang}"]`);
      if (active) {
        active.classList.add("selected");
        if (selected) selected.textContent = active.textContent;
      }

      localStorage.setItem("lang", lang);
    } catch (error) {
      console.error("Erreur lors du chargement des traductions :", error);
    }
  };

  const select = document.getElementById("custom-select");
  const options = document.getElementById("select-options");

  if (select && options) {
    select.addEventListener("click", () => options.classList.toggle("show"));

    options.querySelectorAll("li").forEach((option) => {
      option.addEventListener("click", () => {
        options.classList.remove("show");
        loadLanguage(option.dataset.value);
        window.scrollTo({ top: 0, behavior: "smooth" });
      });
    });

    document.addEventListener("click", (event) => {
      if (!select.contains(event.target)) options.classList.remove("show");
    });
  }

  loadLanguage(getSavedLang());
  scheduleLayout();
});
