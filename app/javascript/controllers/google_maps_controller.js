import { Controller } from "@hotwired/stimulus"
import GMaps from 'gmaps';

// Colours from config/_colors.scss
const NAVY = "#33488F"
const YELLOW = "#FFC65A"
const WHITE = "#FFFFFF"

// A plain map: no shops, stations or buttons on it, only our places
const SIMPLE_MAP = {
  disableDefaultUI: true,
  zoomControl: true,
  styles: [
    { featureType: "poi", stylers: [{ visibility: "off" }] },
    { featureType: "transit", stylers: [{ visibility: "off" }] }
  ]
}

export default class extends Controller {
  static values = {
    markers: Array,
    center: Object,
    user: Object
  }

  connect() {
    if (typeof google === 'undefined') return;

    this.requestUserLocation();

    const markers = this.markersValue;
    const center = this.centerValue;

    const hasCenter = center && center.lat && center.lng;
    const initialLat = hasCenter ? center.lat : 35.681;
    const initialLng = hasCenter ? center.lng : 139.767;

    this.map = new GMaps({ el: this.element, lat: initialLat, lng: initialLng, ...SIMPLE_MAP });

    if (hasCenter) {
      this.map.setCenter(initialLat, initialLng);
      this.map.setZoom(15);
    }

    if (this.userValue.lat) {
      this.map.addMarker({
        lat: this.userValue.lat,
        lng: this.userValue.lng,
        icon: this.userIcon(),
        label: { text: "You", className: "map-marker-you", color: NAVY, fontWeight: "700", fontSize: "12px" },
        zIndex: 1
      });
    }

    // One numbered marker per place card; tapping it shows the card (places-slider controller)
    this.placeMarkers = markers.map((marker, index) => {
      return this.map.addMarker({
        lat: marker.lat,
        lng: marker.lng,
        icon: this.numberIcon(index + 1, false),
        zIndex: 2,
        click: () => {
          this.highlight(index);
          this.dispatch("select", { detail: { index: index } });
        }
      });
    });

    if (markers.length > 0) {
      this.highlight(0);
    }

    const points = this.userValue.lat ? [...markers, this.userValue] : markers;
    if (points.length > 1 && hasCenter) {
      this.map.fitLatLngBounds(points);
    }
  }

  // The places-slider controller scrolled to another card
  select(event) {
    this.highlight(event.detail.index);
    const marker = this.placeMarkers[event.detail.index];
    if (marker) this.map.map.panTo(marker.getPosition());
  }

  // The chosen place's marker: navy with a yellow ring, and its name under it
  highlight(index) {
    this.placeMarkers.forEach((marker, i) => {
      const chosen = i === index;
      marker.setIcon(this.numberIcon(i + 1, chosen));
      marker.setZIndex(chosen ? 3 : 2);
      marker.setLabel(chosen ? {
        text: this.markersValue[i].name,
        className: "map-marker-name",
        color: WHITE,
        fontWeight: "700",
        fontSize: "13px"
      } : null);
    });
  }

  // A round marker with the place's number in it, drawn as an SVG picture
  numberIcon(number, chosen) {
    const size = chosen ? 44 : 34;
    const fill = chosen ? NAVY : WHITE;
    const ring = chosen ? YELLOW : NAVY;
    const text = chosen ? WHITE : NAVY;
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}">
      <circle cx="${size / 2}" cy="${size / 2}" r="${size / 2 - 3}" fill="${fill}" stroke="${ring}" stroke-width="4"/>
      <text x="50%" y="50%" dy="0.35em" text-anchor="middle" font-family="Nunito, sans-serif"
            font-weight="700" font-size="${size / 2}" fill="${text}">${number}</text>
    </svg>`;

    return {
      url: `data:image/svg+xml;charset=UTF-8,${encodeURIComponent(svg)}`,
      anchor: new google.maps.Point(size / 2, size / 2),
      labelOrigin: new google.maps.Point(size / 2, size + 16)
    };
  }

  // The user: a navy dot with a white edge, "You" under it
  userIcon() {
    const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24">
      <circle cx="12" cy="12" r="11" fill="${NAVY}" fill-opacity="0.2"/>
      <circle cx="12" cy="12" r="7" fill="${NAVY}" stroke="${WHITE}" stroke-width="3"/>
    </svg>`;

    return {
      url: `data:image/svg+xml;charset=UTF-8,${encodeURIComponent(svg)}`,
      anchor: new google.maps.Point(12, 12),
      labelOrigin: new google.maps.Point(12, 36)
    };
  }

  requestUserLocation() {
    const urlParams = new URLSearchParams(window.location.search);
    const hasLocation = urlParams.get('user_lat') && urlParams.get('user_lng');

    if (navigator.geolocation && !hasLocation) {
      navigator.geolocation.getCurrentPosition(
        (position) => {
          if (!urlParams.get('query')?.trim()) urlParams.delete('query');
          urlParams.set('user_lat', position.coords.latitude);
          urlParams.set('user_lng', position.coords.longitude);
          window.location.search = urlParams.toString();
        }
      );
    }
  }
}
