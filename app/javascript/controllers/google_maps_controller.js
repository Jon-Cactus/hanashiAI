import { Controller } from "@hotwired/stimulus"
import GMaps from 'gmaps';

export default class extends Controller {
  static values = {
    markers: Array,
    center: Object
  }

  connect() {
    if (typeof google === 'undefined') return;

    this.requestUserLocation();

    const markers = this.markersValue;
    const center = this.centerValue;

    const hasCenter = center && center.lat && center.lng;
    const initialLat = hasCenter ? center.lat : 35.681;
    const initialLng = hasCenter ? center.lng : 139.767;

    const map = new GMaps({ el: this.element, lat: initialLat, lng: initialLng });

    if (hasCenter) {
      map.setCenter(initialLat, initialLng);
      map.setZoom(13);
    }

    if (markers && markers.length > 0) {
      markers.forEach((marker) => {
        map.addMarker({
          lat: marker.lat,
          lng: marker.lng,
          infoWindow: {
            content: marker.info_window_html
          }
        });
      });

      if (markers.length > 1 && hasCenter) {
        map.fitLatLngBounds(markers);
      }
    }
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
